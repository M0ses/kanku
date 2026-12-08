# Copyright (c) 2016 SUSE LLC
#
# This program is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License version 2 as
# published by the Free Software Foundation.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program (see the file COPYING); if not, write to the
# Free Software Foundation, Inc.,
# 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301, USA
#
package Kanku::Handler::ExecuteCommandViaConsole;

use Moose;
use Kanku::Util::VM;
use Kanku::Util::VM::Console;
use Kanku::Util::NSpawn::Console;
use Kanku::Config::Defaults;

sub gui_config {[]}
sub distributable { 1 }
with 'Kanku::Roles::Handler';

has [qw/domain_name login_user login_pass/] => (is=>'rw',isa=>'Str',lazy=>1,default=>'');
has timeout => (is=>'rw',isa=>'Int',lazy=>1,default=>3600);
has commands => (is=>'rw',isa=>'ArrayRef',default=>sub { [] });

has context2env => (
  is      => 'rw',
  isa     => 'HashRef',
  lazy    => 1,
  default => sub { {} },
);

sub prepare {
  my $self = shift;
  my $ctx  = $self->job()->context();

  $self->domain_name($ctx->{domain_name}) if ( ! $self->domain_name && $ctx->{domain_name});
  $self->evaluate_console_credentials;

  return {
    code    => 0,
    message => "Nothing todo"
  };
}

sub execute {
  my $self   = shift;
  my $ctx    = $self->job()->context();
  my $logger = $self->logger;
  my $con;
  my $results;

  my %context2env;
  $context2env{uc $_} = $ctx->{$_} for (keys %{$self->context2env});

  my $vm_type = Kanku::Config::Defaults->get("Kanku::Config::GlobalVars", 'vm_type')
             || $ctx->{vm_type}
             || 'kvm';

  if ($vm_type eq 'nspawn') {
    $con = Kanku::Util::NSpawn::Console->new(
      domain_name  => $self->domain_name,
      login_user   => $self->login_user(),
      login_pass   => $self->login_pass(),
      job_id       => $self->job->id,
      cmd_timeout  => $self->timeout,
      context2env  => \%context2env,
    );
  } else {
    $con = Kanku::Util::VM::Console->new(
      domain_name => $self->domain_name,
      login_user  => $self->login_user(),
      login_pass  => $self->login_pass(),
      job_id      => $self->job->id,
      cmd_timeout => $self->timeout,
      log_file    => $ctx->{log_file} || q{},
      log_stdout  => defined ($ctx->{log_stdout}) ? $ctx->{log_stdout} : 1,
      no_wait_for_bootloader => 1,
      context2env => \%context2env,
    );
  }

  $con->init();
  $con->login();

  foreach my $cmd ( @{$self->commands} ) {

      my $out = $con->cmd($cmd);

      push @$results, {
        command     => $cmd,
        exit_status => 0,
        message     => $out
      };
  }

  $con->logout();

  return {
    code        => 0,
    message     => "All commands on console executed successfully",
    subresults  => $results
  };

}

__PACKAGE__->meta->make_immutable;

1;

__END__

=head1 NAME

Kanku::Handler::ExecuteCommandViaConsole - execute commands on the serial console

=head1 SYNOPSIS

Here is an example how to configure the module in your jobs file or KankuFile

  -
    use_module: Kanku::Handler::ExecuteCommandViaConsole
    options:
      login_user: kanku
      login_pass: kankusho
      timeout: 600
      commands:
        - /bin/true
        - echo "Hello World!"
        - ...

=head1 DESCRIPTION

This handler logs into serial console and executes the configured commands

=head1 OPTIONS

  timeout - seconds to wait for command to return

=head1 CONTEXT

=head2 getters

  domain_name

  login_user

  login_pass

=head2 setters

NONE

=head1 DEFAULTS

NONE

=cut
