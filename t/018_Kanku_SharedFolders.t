use strict;
use warnings;

use Test::More tests => 23;
use FindBin;
use lib "$FindBin::Bin/lib";

use Kanku::Test::MockConsole;
use Kanku::Test::MockLogger;
use Path::Tiny;
use Log::Log4perl;

Log::Log4perl->init("$FindBin::Bin/etc/log_to_dev_null.conf");

require_ok('Kanku::Handler::SetJobContext');
require_ok('Kanku::Handler::CreateDomain');
require_ok('Kanku::Util::VM');
require_ok('Kanku::Test::MockJob');


# Test 1: SetJobContext propagates shared_folders and cache_9p into context
{
  my $job = Kanku::Test::MockJob->new();
  is(
    ref($job->context),
    'HASH',
    'Kanku::Test::MockJob context returns a HashRef'
  );
  my $handler = Kanku::Handler::SetJobContext->new(
    job            => $job,
    logger         => Kanku::Test::MockLogger->new(),
    cache_9p       => 'none',
    shared_folders => [
      { host_dir => '/host/dir1', mnt_dir => '/guest/dir1' },
      { host_dir => '/host/dir2', mnt_dir => '/guest/dir2' },
    ],
  );
  $handler->execute();
  is_deeply(
    $job->context->{shared_folders},
    [
      { host_dir => '/host/dir1', mnt_dir => '/guest/dir1' },
      { host_dir => '/host/dir2', mnt_dir => '/guest/dir2' },
    ],
    'SetJobContext correctly propagated shared_folders to context'
  );
  is(
    $job->context->{cache_9p},
    'none',
    'SetJobContext correctly propagated cache_9p to context'
  );
}

# Test 2: CreateDomain default attributes and normalization
{
  my $cd = Kanku::Handler::CreateDomain->new(
    logger => Kanku::Test::MockLogger->new(),
  );
  is_deeply(
    $cd->shared_folders,
    [],
    'CreateDomain default shared_folders is []'
  );
  is(
    $cd->cache_9p,
    'mmap',
    'CreateDomain default cache_9p is mmap'
  );

  # Legacy use_9p normalization
  $cd->use_9p(1);
  $cd->host_dir_9p('/legacy/host');
  $cd->mnt_dir_9p('/legacy/guest');
  $cd->accessmode_9p('squash');

  my $norm_legacy = $cd->get_normalized_shared_folders();
  is_deeply(
    $norm_legacy,
    [
      {
        host_dir   => '/legacy/host',
        mnt_dir    => '/legacy/guest',
        accessmode => 'squash',
        cache      => 'mmap',
        noauto     => 0,
        target     => 'kankushare',
      }
    ],
    'Legacy use_9p correctly normalized with target kankushare and mmap cache'
  );

  # Multiple shared_folders added alongside legacy share with custom cache
  $cd->shared_folders([
    {
      host_dir   => '/extra/host1',
      mnt_dir    => '/extra/guest1',
      accessmode => 'mapped',
      cache      => 'none',
      noauto     => 1,
    },
    {
      host_dir => '/extra/host2',
      mnt_dir  => '/extra/guest2',
      target   => 'custom_tag',
    },
  ]);

  my $norm_multi = $cd->get_normalized_shared_folders();
  is_deeply(
    $norm_multi,
    [
      {
        host_dir   => '/legacy/host',
        mnt_dir    => '/legacy/guest',
        accessmode => 'squash',
        cache      => 'mmap',
        noauto     => 0,
        target     => 'kankushare',
      },
      {
        host_dir   => '/extra/host1',
        mnt_dir    => '/extra/guest1',
        accessmode => 'mapped',
        cache      => 'none',
        noauto     => 1,
        target     => 'kankushare_1',
      },
      {
        host_dir   => '/extra/host2',
        mnt_dir    => '/extra/guest2',
        accessmode => 'squash',
        cache      => 'mmap',
        noauto     => 0,
        target     => 'custom_tag',
      },
    ],
    'Consolidated normalization preserves legacy share and inherits/sets cache'
  );
}

# Test 3: CreateDomain _setup_9p writes fstab entries with cache option
{
  @Kanku::Test::MockConsole::CmdBuffer = ();
  my $cd = Kanku::Handler::CreateDomain->new(
    use_9p         => 1,
    host_dir_9p    => '/host/a',
    mnt_dir_9p     => '/guest/a',
    shared_folders => [
      { host_dir => '/host/b', mnt_dir => '/guest/b', cache => 'none' },
    ],
  );

  my $con = Kanku::Test::MockConsole->new();
  $cd->_setup_9p($con);

  my @cmds = @Kanku::Test::MockConsole::CmdBuffer;
  ok(grep(/mkdir -p \/guest\/a/, @cmds), 'Created mount directory for share a');
  ok(
    grep(/kankushare \/guest\/a 9p.*cache=mmap/, @cmds),
    'Fstab entry for share a uses default cache=mmap'
  );
  ok(grep(/mkdir -p \/guest\/b/, @cmds), 'Created mount directory for share b');
  ok(
    grep(/kankushare_1 \/guest\/b 9p.*cache=none/, @cmds),
    'Fstab entry for share b uses custom cache=none'
  );
  ok(grep(/^mount -a$/, @cmds), 'Executed mount -a');
}

# Test 4: Kanku::Util::VM XML generation for multiple shared folders with cache
{
  my $tmp1 = Path::Tiny->tempdir;
  my $tmp2 = Path::Tiny->tempdir;

  my $vm = Kanku::Util::VM->new(
    domain_name        => 'test-vm',
    memory             => '1G',
    skip_memory_checks => 1,
    use_9p             => 1,
    host_dir_9p        => $tmp1->stringify,
    shared_folders     => [
      {
        host_dir   => $tmp2->stringify,
        accessmode => 'passthrough',
        cache      => 'none',
      }
    ],
  );

  my $xml = $vm->process_template("");

  like(
    $xml,
    qr{<target dir='kankushare'/>},
    'VM hostshare XML includes legacy target kankushare'
  );
  like(
    $xml,
    qr{<target dir='kankushare_1'/>},
    'VM hostshare XML includes second target kankushare_1'
  );
  like(
    $xml,
    qr{<alias name='fs1'/>},
    'VM hostshare XML includes unique alias fs1'
  );
  like(
    $xml,
    qr{<driver type='path' cache='mmap'/>},
    'VM hostshare XML uses default cache=mmap for legacy share'
  );
  like(
    $xml,
    qr{<driver type='path' cache='none'/>},
    'VM hostshare XML uses custom cache=none for second share'
  );
}

# Test 5: Default shared_folders and cache_9p loaded from Defaults
{
  my $orig_get = \&Kanku::Config::Defaults::get;
  no warnings 'redefine';
  local *Kanku::Config::Defaults::get = sub {
    my ($class, $pkg, $var) = @_;
    if ($pkg eq 'Kanku::Handler::CreateDomain') {
      if ($var eq 'shared_folders') {
        return [
          { host_dir => '/default/host', mnt_dir => '/default/guest' }
        ];
      }
      if ($var eq 'cache_9p') {
        return 'mmap';
      }
    }
    return $orig_get->(@_);
  };

  my $cd_def = Kanku::Handler::CreateDomain->new(
    logger => Kanku::Test::MockLogger->new(),
  );

  is_deeply(
    $cd_def->shared_folders,
    [
      { host_dir => '/default/host', mnt_dir => '/default/guest' }
    ],
    'CreateDomain inherits default shared_folders from config defaults'
  );
  is(
    $cd_def->cache_9p,
    'mmap',
    'CreateDomain inherits default cache_9p from config defaults'
  );
}

exit 0;
