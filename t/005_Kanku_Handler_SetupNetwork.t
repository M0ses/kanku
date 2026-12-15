#!/usr/bin/env perl

use strict;
use warnings;

use Test::More tests => 4;
use Kanku::Test::MockConsole;
use Kanku::Test::MockLogger;
use Kanku::Test::MockJob;
use Data::Dumper;

use_ok("Kanku::Handler::SetupNetwork");

my $logger = Kanku::Test::MockLogger->new();
my $job    = Kanku::Test::MockJob->new();

# Instantiate handler with mocked logger, job, and arrayref interfaces
my $h = Kanku::Handler::SetupNetwork->new(
  interfaces => [],
  logger     => $logger,
  job        => $job,
);

ok(! (defined($h->_configure_resolver)),
   "Checking return if resolv not defined");

$h->resolv({});
my $con = Kanku::Test::MockConsole->new();
$h->_con($con);

is($h->_configure_resolver($con), 1,
   "Checking return if resolv is defined but empty");
is($Kanku::Test::MockConsole::CmdBuffer[0],
   'echo -en "" > /etc/resolv.conf',
   "Checking command if resolv is defined but empty");
