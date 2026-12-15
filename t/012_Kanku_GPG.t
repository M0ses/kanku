#!/usr/bin/perl

use strict;
use warnings;

use Test::More tests => 2;
use File::Temp;
use FindBin;

my $fixtures_dir = "$FindBin::Bin/fixtures";
my $gpgkeys_pub  = "$fixtures_dir/gpgkeys.pub";

my $tempdir = File::Temp::tempdir(CLEANUP => 1);
$::ENV{GNUPGHOME} = $tempdir;

# The fixture keys expired in 2025; configure faked system time so GnuPG
# treats them as valid and avoids hanging on network WKD / keyserver lookups.
open(my $fh, '>', "$tempdir/gpg.conf")
  or die "Cannot open $tempdir/gpg.conf: $!";
print $fh "faked-system-time 20240101T000000\n";
close($fh);

system("gpg -q --import $gpgkeys_pub");

use_ok('Kanku::GPG');

my $gpg = Kanku::GPG->new(
  message    => "Hallo Frank",
  recipients => ['frank@samaxi.de', 'adrian@suse.de'],
);
my $got = $gpg->encrypt;
# Match armored PGP message boundaries. Wrap across lines with /x, escaping
# literal spaces in "PGP MESSAGE" so extended whitespace mode preserves them.
my $pgp_re = qr{
  ^-----BEGIN\ PGP\ MESSAGE-----\n
  .*\n
  -----END\ PGP\ MESSAGE-----\n$
}smx;
ok($got =~ $pgp_re, "valid gpg message") || print $got;

exit 0;
