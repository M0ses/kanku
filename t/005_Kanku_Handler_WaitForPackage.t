#!/usr/bin/env perl

use strict;
use warnings;

use Test::More tests => 5;
use Kanku::Test::MockLogger;
use Kanku::Test::MockJob;
use Try::Tiny;

# -------------------------------------------------------------
# Mocking Net::OBS::Client::Project
# -------------------------------------------------------------
package Net::OBS::Client::Project;

use strict;
use warnings;

BEGIN {
  # Register in %INC to prevent Perl from loading the real vendor module
  # when Kanku::Handler::WaitForPackage calls 'use Net::OBS::Client::Project'.
  $INC{'Net/OBS/Client/Project.pm'} = 'mock';
}

our $mock_code = 'published';
our $mock_dirty = 0;
our $mock_resultlist = {
  result => [
    {
      repository => 'images_leap_15_6',
      arch       => 'x86_64',
      status     => [
        {
          package => 'openSUSE-Leap-15.6-JeOS',
          code    => 'succeeded',
        },
        {
          package => 'openSUSE-Leap-15.6-JeOS:container',
          code    => 'succeeded',
        }
      ]
    }
  ]
};

sub new {
  my ($class, %args) = @_;
  return bless \%args, $class;
}

sub code {
  return $mock_code;
}

sub dirty {
  return $mock_dirty;
}

sub fetch_resultlist {
  return $mock_resultlist;
}

# -------------------------------------------------------------
# Test Suite Main
# -------------------------------------------------------------
package main;

use_ok("Kanku::Handler::WaitForPackage");

my $logger = Kanku::Test::MockLogger->new();
my $job    = Kanku::Test::MockJob->new();

# -------------------------------------------------------------
# Test Case 1: All packages built and published
# -------------------------------------------------------------
{
  $Net::OBS::Client::Project::mock_code = 'published';
  $Net::OBS::Client::Project::mock_dirty = 0;
  $Net::OBS::Client::Project::mock_resultlist = {
    result => [
      {
        repository => 'images_leap_15_6',
        arch       => 'x86_64',
        status     => [
          {
            package => 'openSUSE-Leap-15.6-JeOS',
            code    => 'succeeded',
          },
          {
            package => 'openSUSE-Leap-15.6-JeOS:container',
            code    => 'succeeded',
          }
        ]
      }
    ]
  };

  my $handler = Kanku::Handler::WaitForPackage->new(
    project       => 'devel:kanku:images',
    package       => 'openSUSE-Leap-15.6-JeOS',
    repository    => 'images_leap_15_6',
    arch          => 'x86_64',
    timeout       => 10,
    poll_interval => 1,
    logger        => $logger,
    job           => $job,
  );

  my $res = $handler->execute();
  is($res->{state}, 'succeed', 'All builds succeeded and got published');
}

# -------------------------------------------------------------
# Test Case 2: Terminal failure in build status
# -------------------------------------------------------------
{
  $Net::OBS::Client::Project::mock_code = 'published';
  $Net::OBS::Client::Project::mock_dirty = 0;
  $Net::OBS::Client::Project::mock_resultlist = {
    result => [
      {
        repository => 'images_leap_15_6',
        arch       => 'x86_64',
        status     => [
          {
            package => 'openSUSE-Leap-15.6-JeOS',
            code    => 'failed',
          }
        ]
      }
    ]
  };

  my $handler = Kanku::Handler::WaitForPackage->new(
    project       => 'devel:kanku:images',
    package       => 'openSUSE-Leap-15.6-JeOS',
    repository    => 'images_leap_15_6',
    arch          => 'x86_64',
    timeout       => 10,
    poll_interval => 1,
    logger        => $logger,
    job           => $job,
  );

  my $ok = 0;
  try {
    $handler->execute();
  } catch {
    my $e = $_;
    if ($e =~ /Build failed for: openSUSE-Leap-15.6-JeOS/) {
      $ok = 1;
    }
  };
  ok($ok, 'Bails out early on terminal build failure');
}

# -------------------------------------------------------------
# Test Case 3: Timeout waiting for pending builds
# -------------------------------------------------------------
{
  $Net::OBS::Client::Project::mock_code = 'building';
  $Net::OBS::Client::Project::mock_dirty = 1;
  $Net::OBS::Client::Project::mock_resultlist = {
    result => [
      {
        repository => 'images_leap_15_6',
        arch       => 'x86_64',
        status     => [
          {
            package => 'openSUSE-Leap-15.6-JeOS',
            code    => 'building',
          }
        ]
      }
    ]
  };

  my $handler = Kanku::Handler::WaitForPackage->new(
    project       => 'devel:kanku:images',
    package       => 'openSUSE-Leap-15.6-JeOS',
    repository    => 'images_leap_15_6',
    arch          => 'x86_64',
    timeout       => 2,
    poll_interval => 1,
    logger        => $logger,
    job           => $job,
  );

  my $ok = 0;
  try {
    $handler->execute();
  } catch {
    my $e = $_;
    if ($e =~ /Timeout \(2 sec\) exceeded waiting for package/) {
      $ok = 1;
    }
  };
  ok($ok, 'Triggers timeout if packages are pending for too long');
}

# -------------------------------------------------------------
# Test Case 4: Project is dirty or not fully published
# -------------------------------------------------------------
{
  # In this scenario, packages built successfully, but publish is pending
  $Net::OBS::Client::Project::mock_code = 'publishing';
  $Net::OBS::Client::Project::mock_dirty = 1;
  $Net::OBS::Client::Project::mock_resultlist = {
    result => [
      {
        repository => 'images_leap_15_6',
        arch       => 'x86_64',
        status     => [
          {
            package => 'openSUSE-Leap-15.6-JeOS',
            code    => 'succeeded',
          }
        ]
      }
    ]
  };

  my $handler = Kanku::Handler::WaitForPackage->new(
    project       => 'devel:kanku:images',
    package       => 'openSUSE-Leap-15.6-JeOS',
    repository    => 'images_leap_15_6',
    arch          => 'x86_64',
    timeout       => 2,
    poll_interval => 1,
    logger        => $logger,
    job           => $job,
  );

  my $ok = 0;
  try {
    $handler->execute();
  } catch {
    my $e = $_;
    if ($e =~ /Timeout \(2 sec\) exceeded waiting for package/) {
      $ok = 1;
    }
  };
  ok($ok, 'Timeout waiting for dirty/unpublished project to resolve');
}

1;
