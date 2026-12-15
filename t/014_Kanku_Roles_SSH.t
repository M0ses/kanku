use strict;
use warnings;

use Test::More tests => 7;
use FindBin;
use lib "$FindBin::Bin/../lib";
use lib "$FindBin::Bin/lib";

use Kanku::Config;
use Kanku::Job;
use Libssh::Session q(:all);

#
# Initialize config for test execution
#
Kanku::Config->initialize;

#
# Define a test consumer class that implements Kanku::Roles::SSH
#
{
  package TestSSHConsumer;
  use Moose;

  # Required attribute for Kanku::Roles::SSH
  has 'timeout' => (
    is      => 'rw',
    isa     => 'Int',
    default => 300,
  );

  with 'Kanku::Roles::SSH';
}

my $job = Kanku::Job->new();
$job->context()->{ipaddress} = '127.0.0.1';

my $ssh_consumer = TestSSHConsumer->new(
  job => $job,
);

#
# Test 1: Verify role consumption
#
ok(
  $ssh_consumer->does('Kanku::Roles::SSH'),
  'Consumer consumes Kanku::Roles::SSH'
);

#
# Test 2: Check default passphrase value
#
is($ssh_consumer->passphrase, '', 'passphrase defaults to empty string');

#
# Test 3: Set and get passphrase attribute
#
$ssh_consumer->passphrase('secret123');
is($ssh_consumer->passphrase, 'secret123', 'passphrase attribute can be set');

#
# Test 4: Default connection options
#
is($ssh_consumer->username, 'root', 'Default username is root');
is($ssh_consumer->port, 22, 'Default port is 22');

#
# Test 5 & 6: Verify passphrase is forwarded to auth_publickey_auto
# We temporarily override Libssh::Session methods to verify arguments
# without requiring an active remote SSH daemon.
#
my $captured_auth_opts;
{
  no warnings 'redefine';
  my $orig_new = \&Libssh::Session::new;
  my $orig_connect = \&Libssh::Session::connect;
  my $orig_auth = \&Libssh::Session::auth_publickey_auto;

  local *Libssh::Session::connect = sub { return SSH_OK };
  local *Libssh::Session::auth_publickey_auto = sub {
    my ($self, %opts) = @_;
    $captured_auth_opts = \%opts;
    return SSH_AUTH_SUCCESS;
  };

  # Case A: passphrase is set
  $ssh_consumer->connect();
  is_deeply(
    $captured_auth_opts,
    { passphrase => 'secret123' },
    'auth_publickey_auto receives passphrase when configured'
  );

  # Case B: passphrase is empty
  $captured_auth_opts = undef;
  my $no_pass_consumer = TestSSHConsumer->new(job => $job);
  $no_pass_consumer->connect();
  is_deeply(
    $captured_auth_opts,
    {},
    'auth_publickey_auto receives empty options when passphrase not set'
  );
}
