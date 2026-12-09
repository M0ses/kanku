use strict;
use warnings;

use Test::More tests => 16;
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

# Mock Job and Context for Handler testing
{
  package Mock::Job;
  sub new { bless { _ctx => {} }, shift }
  sub id  { 42 }
  sub context { shift->{_ctx} }
}

# Test 1: SetJobContext propagates shared_folders into job context
{
  my $job = Mock::Job->new();
  my $handler = Kanku::Handler::SetJobContext->new(
    job            => $job,
    logger         => Kanku::Test::MockLogger->new(),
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
        noauto     => 0,
        target     => 'kankushare',
      }
    ],
    'Legacy use_9p correctly normalized with target kankushare'
  );

  # Multiple shared_folders added alongside legacy share
  $cd->shared_folders([
    {
      host_dir   => '/extra/host1',
      mnt_dir    => '/extra/guest1',
      accessmode => 'mapped',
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
        noauto     => 0,
        target     => 'kankushare',
      },
      {
        host_dir   => '/extra/host1',
        mnt_dir    => '/extra/guest1',
        accessmode => 'mapped',
        noauto     => 1,
        target     => 'kankushare_1',
      },
      {
        host_dir   => '/extra/host2',
        mnt_dir    => '/extra/guest2',
        accessmode => 'squash',
        noauto     => 0,
        target     => 'custom_tag',
      },
    ],
    'Consolidated normalization preserves legacy share and appends new shares'
  );
}

# Test 3: CreateDomain _setup_9p writes fstab entries for each share
{
  @Kanku::Test::MockConsole::CmdBuffer = ();
  my $cd = Kanku::Handler::CreateDomain->new(
    use_9p         => 1,
    host_dir_9p    => '/host/a',
    mnt_dir_9p     => '/guest/a',
    shared_folders => [
      { host_dir => '/host/b', mnt_dir => '/guest/b' },
    ],
  );

  my $con = Kanku::Test::MockConsole->new();
  $cd->_setup_9p($con);

  my @cmds = @Kanku::Test::MockConsole::CmdBuffer;
  ok(grep(/mkdir -p \/guest\/a/, @cmds), 'Created mount directory for share a');
  ok(grep(/kankushare \/guest\/a 9p/, @cmds), 'Fstab entry for share a');
  ok(grep(/mkdir -p \/guest\/b/, @cmds), 'Created mount directory for share b');
  ok(grep(/kankushare_1 \/guest\/b 9p/, @cmds), 'Fstab entry for share b');
  ok(grep(/^mount -a$/, @cmds), 'Executed mount -a');
}

# Test 4: Kanku::Util::VM XML generation for multiple shared folders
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
}

# Test 5: Default shared_folders loaded from Kanku::Config::Defaults
{
  my $orig_get = \&Kanku::Config::Defaults::get;
  no warnings 'redefine';
  local *Kanku::Config::Defaults::get = sub {
    my ($class, $pkg, $var) = @_;
    if ($pkg eq 'Kanku::Handler::CreateDomain' && $var eq 'shared_folders') {
      return [
        { host_dir => '/default/host', mnt_dir => '/default/guest' }
      ];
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
}

exit 0;
