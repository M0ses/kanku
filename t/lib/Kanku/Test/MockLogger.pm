package Kanku::Test::MockLogger;

use strict;
use warnings;

sub new   { 
  my $self = bless({
		  _debug => [],
		  _trace => [],
		  _info  => [],
		  _warn  => [],
		  _LF    => [],
	  } ,$_[0]);
  return $self;
}
sub debug { _log(@_); }
sub trace { _log(@_); }
sub info  { _log(@_); }
sub warn  { _log(@_); }
sub logfile  { return @{$_[0]->{_LF}}; }

sub _log {
  my ($self,  @loglines) = @_;
  my $ll = (caller(1))[3];
  $ll =~ s/.*::(.*)/$1/;
  push @{$self->{"_$ll"}}, @loglines;
  push @{$self->{"_LF"}}, @loglines;
}
 
1;
