package Kanku::Test::MockJob;

use strict;
use warnings;

# Constructor for mock job instances, accepting optional initial context and id
# to facilitate unit testing of handlers and helpers expecting job objects.
sub new {
  my ($class, %args) = @_;
  my $self = {
    _id      => $args{id} || '1',
    _context => $args{context} || {},
  };
  return bless($self, $class);
}

# Accessor/mutator for job id.
sub id {
  my ($self, $val) = @_;
  $self->{_id} = $val if defined $val;
  return $self->{_id};
}

# Accessor/mutator for job context; guarantees a Hashref return.
sub context {
  my ($self, $val) = @_;
  $self->{_context} = $val if (defined($val) && ref($val) eq 'HASH');
  return $self->{_context};
}

1;
