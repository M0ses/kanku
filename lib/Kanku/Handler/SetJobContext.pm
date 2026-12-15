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
package Kanku::Handler::SetJobContext;

use Moose;

sub gui_config {
  [
    {
      param => 'images_dir',
      type  => 'text',
      label => 'Image Directory',
    },
    {
      param => 'domain_name',
      type  => 'text',
      label => 'Domain Name',
    },
    {
      param => 'vm_template_file',
      type  => 'text',
      label => 'VM Template File',
    },
    {
      param => 'offline',
      type  => 'checkbox',
      label => 'Offline Mode',
    },
    {
      param => 'domain_autostart',
      type  => 'checkbox',
      label => 'Autostart domain',
    },
    {
      param  => 'gitlab_merge_request_id',
      type   => 'text',
      label  => 'Gitlab Merge Request ID (requires manual fetch)',
    },
    {
      param  => 'ipaddress',
      type   => 'text',
      label  => 'IP Address of Guest (use carefully, usually set by e.g. CreateDomain)',
    },
  ];
}
sub distributable { 0 }
with 'Kanku::Roles::Handler';

has [qw/
        obsurl         project         package
        vm_image_file   vm_image_url    vm_template_file
        domain_name     host_interface  management_interface
        cache_dir       images_dir
	login_user	login_pass
	privatekey_path publickey_path
        ipaddress
        host_dir_9p	accessmode_9p   cache_9p        snapshot_name
	gituser         gitpass         giturl
	git_revision    gitlab_merge_request_id
    /
] => (is=>'rw',isa=>'Str');

has [qw/
  skip_all_checks
  skip_check_project
  skip_check_package
  skip_download
  offline
  domain_autostart
/] => (is => 'ro', isa => 'Bool',default => 0 );

has [qw/
  tmp_image_file
/] => (is => 'rw', isa => 'Object|Undef');

# Allow passing a list of shared folders into job context
has shared_folders => (is => 'rw', isa => 'ArrayRef', default => sub { [] });

sub execute {
  my $self = shift;
  my $ctx  = $self->job()->context();
  $ctx->{job_id} = $self->job->id;
  for my $var (qw/
    domain_name vm_template_file host_interface images_dir cache_dir ipaddress
    login_user login_pass
    privatekey_path publickey_path
    host_dir_9p accessmode_9p cache_9p
    vm_image_file management_interface snapshot_name domain_autostart
    gituser gitpass giturl git_revision gitlab_merge_request_id
  /) {
    if ($self->$var()){
      $self->logger->debug("Setting variable $var in context to ".$self->$var());
      $ctx->{$var} = $self->$var();
    }
  }

  if ($self->shared_folders && scalar(@{$self->shared_folders})) {
    $self->logger->debug("Setting variable shared_folders in context")
      if $self->logger;
    $ctx->{shared_folders} = $self->shared_folders;
  }

  my $offline_str = $self->offline ? 'yes' : 'no';
  my $auto_start  = $self->domain_autostart ? 'yes' : 'no';
  my $status_msg  = "Successfully prepared job context (" .
                    "domain: " . ($self->domain_name || 'none') . ", " .
                    "template: " . ($self->vm_template_file || 'none') . ", " .
                    "offline: $offline_str, " .
                    "autostart: $auto_start)";
  return {
    code    => 0,
    state   => 'succeed',
    message => $status_msg
  };
}

__PACKAGE__->meta->make_immutable;

1;

__END__

=head1 NAME

Kanku::Handler::SetJobContext

=head1 SYNOPSIS

Here is an example how to configure the module in your jobs file or KankuFile

  -
    use_module: Kanku::Handler::SetJobContext
    options:
      obsurl: https://api.opensuse.org/public
      ....

=head1 DESCRIPTION

This handler will set the given variables in the job context


=head1 OPTIONS

For further explanation of these options please have a look at the corresponding modules.

      accessmode_9p

      cache_9p

      cache_dir

      domain_name

      gitlab_merge_request_id

      gitpass

      git_revision

      giturl

      gituser

      host_dir_9p

      host_interface

      images_dir

      ipaddress

      login_pass

      login_user

      management_interface

      obsurl

      package

      privatekey_path

      project

      publickey_path

      snapshot_name

      vm_image_file

      vm_image_url

      vm_template_file


=head1 CONTEXT

=head2 getters

NONE

=head2 setters

Please see the OPTIONS section. All given options will be set in the job context.

=head1 DEFAULTS

NONE


=cut

