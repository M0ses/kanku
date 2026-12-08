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
package Kanku::RabbitMQ;
=head1 NAME

Kanku::RabbitMQ - A helper class for Net::AMQP::RabbitMQ

=head1 SYNOPSIS

    my $kmq = Kanku::RabbitMQ->new(%{ $config || {}});
    $kmq->shutdown_file($self->shutdown_file);
    $kmq->connect() or die "Could not connect to rabbitmq\n";
    $kmq->create_queue(
      queue_name    => $self->worker_id,
      routing_key   =>'kanku.to_all_workers'
    );

=cut

use Moose;

use Net::AMQP::RabbitMQ;
use JSON::XS;
use UUID ':all';
use Try::Tiny;
use Carp qw/longmess/;
use Kanku::Helpers;

with 'Kanku::Roles::Logger';

=head1 ATTRIBUTES

=over

=item channel

=item port

=item ssl

=back

=cut

has 'channel' => (is=>'rw',isa=>'Int',default => 1);
has 'port'    => (is=>'rw',isa=>'Int',default => 5671);

has [qw/ssl ssl_verify_host ssl_init/]	=> (is=>'rw',isa=>'Bool',default => 1);

has [qw/
  host vhost user password
  queue_name
  exchange_name
  routing_key
  consumer_id
  ssl_cacert
/] => (is=>'rw',isa=>'Str');

has '+host'	          => ( default => 'localhost');
has '+vhost'	      => ( default => '/kanku');
has '+user'	          => ( default => 'kanku');
has '+password'	      => ( default => 'guest');
has '+exchange_name'  => ( default => 'amq.direct');
has '+routing_key'    => ( default => '');
has '+ssl_cacert'    => ( default => '');

# In RabbitMQ 4.x+, transient non-exclusive queues are deprecated and
# rejected with AMQP error 541 (INTERNAL_ERROR). Dynamic per-process queues
# must be declared as exclusive (exclusive => 1) or durable (durable => 1).
# We default queue_exclusive and queue_auto_delete to 1 for ephemeral queues.
has [qw/
  queue_passive
  queue_durable
  queue_exclusive
  queue_auto_delete
/] => (is => 'rw', isa => 'Bool');

has '+queue_passive'     => (default => 0);
has '+queue_durable'     => (default => 0);
has '+queue_exclusive'   => (default => 1);
has '+queue_auto_delete' => (default => 1);

has queue => (
	  is	  => 'rw',
	  isa	  => 'Object',
);

has shutdown_file => (
	  is	  => 'rw',
	  isa	  => 'Object',
);

#around routing_key => sub {
#        my $orig = shift;
#        my $self = shift;
#	$self->logger->debug(longmess("HERE  @_"));
#        $self->$orig(@_);
#};
#
=head1 METHODS

=head2 connect - connect to a rabbitmq server

 $kmq->connect(no_retry=>1);

=cut

sub connect {
  my ($self, %opts) = @_;
  my $logger = $self->logger;

  $SIG{PIPE} = 'IGNORE';

  $logger->debug(__PACKAGE__."->connect to opts:".Kanku::Helpers->dump_it(\%opts));
  $self->queue(Net::AMQP::RabbitMQ->new());

  my @connect_opts = (
    $self->host,
    {
      vhost           => $self->vhost,
      user            => $self->user,
      password	      => $self->password,
      port            => $self->port,
      ssl             => $self->ssl,
      ssl_cacert      => $self->ssl_cacert || '/etc/ssl/ca-bundle.pem',
      ssl_verify_host => $self->ssl_verify_host,
      ssl_init        => $self->ssl_init,
    }
  );

  $logger->debug("Trying to connect to rabbitmq with the following options: ".Kanku::Helpers->dump_it(\@connect_opts));

  my $connect_success = 0;
  while (! $connect_success ) {
    try {
      $self->queue->connect(@connect_opts);
      $connect_success = 1;
    } catch {
      if ( $self->shutdown_file ) {
        my $msg = "Found shutdown file '"
          . $self->shutdown_file
          . "' while trying to connect to rabbitmq\n";
        die $msg if ( -f $self->shutdown_file);
      }
      $logger->trace("Error while connecting to RabbitMQ: '$_'");
      die "Could not connect to RabbitMQ: $_" if $opts{no_retry};
      sleep 1;
    };

  }

  $logger->info("Connection rabbitmq on ".$self->host." established successfully");

  $self->queue->channel_open($self->channel);

  return $self->queue;
}

=head2 connect_info - return a hash ref containing config for connect

=cut

sub connect_info {
  my ($self) = @_;
  return  {
    host              => $self->host,
    vhost             => $self->vhost,
    user              => $self->user,
    password          => $self->password,
    port              => $self->port,
    ssl               => $self->ssl,
    ssl_cacert        => $self->ssl_cacert,
    ssl_verify_host   => $self->ssl_verify_host,
    ssl_init          => $self->ssl_init,
    queue_passive     => $self->queue_passive,
    queue_durable     => $self->queue_durable,
    queue_exclusive   => $self->queue_exclusive,
    queue_auto_delete => $self->queue_auto_delete,
  };
}
#
=head2 recv - wait and read new incoming messages

=cut

sub recv {
  my ($self, @opts) = @_;
  my $logger = $self->logger;

  $logger->trace("Waiting for message on channel:     '".$self->channel."'");
  $logger->trace("                       queue:       '".$self->queue_name."'");
  $logger->trace("                       routing_key: '".$self->routing_key."'");
  $logger->trace("                       opts:        '@opts'");
  my $msg;
  try {
    $msg = $self->queue->recv(@opts);
    $logger->trace("Recieved data:".Kanku::Helpers->dump_it($msg)) if $msg;
  } catch {
    $logger->error('Error while receiving message on queue "'.$self->queue_name.'/'.$self->routing_key.'": '.$_);
    $self->reconnect();
  };
  return $msg;
}

=head2 publish - send a message

   $kmq->publish($routing_key, $data, $opts);

=cut

sub publish {
  my ($self, $rk, $data, $opts) = @_;

  $self->routing_key($rk) if $rk;
  $opts = {exchange => $self->exchange_name} unless $opts;
  my $logger = $self->logger;

  $logger->trace("Publishing for message:");
  $logger->trace("  channel    : '" . $self->channel        . "'");
  $logger->trace("  routing_key: '" . $self->routing_key    . "'");
  $logger->trace("  data       : '" . Kanku::Helpers->dump_it($data) . "'");
  $logger->trace("  opts       : '" . Kanku::Helpers->dump_it($opts) . "'");

  try {
    my $ans = $self->queue->publish($self->channel, $self->routing_key, $data, $opts);
  } catch {
    $logger->error('Error while publishing message (routing_key: '.$self->routing_key.'): '.$_);
    $self->reconnect();
    $self->queue->publish($self->channel, $self->routing_key, $data, $opts);
  };
}

=head2 create_queue -

=cut
sub create_queue {
  my ($self, %opts) = @_;

  # Map queue declaration options (e.g. exclusive => 1) to queue_* attributes
  for my $opt (qw/passive durable exclusive auto_delete/) {
    my $k = "queue_$opt";
    if (exists $opts{$opt}) {
      $opts{$k} = delete $opts{$opt};
    }
  }

  while ( my ($key, $value) = each(%opts)) {
    $self->$key($opts{$key}) if $self->can($key) && defined($value);
  }

  $self->logger->debug(
    "Creating new queue ('".
    join("','",
      $self->channel,
      ($self->queue_name ||''),
      $self->exchange_name,
      ($self->routing_key||'')
    ).
    "')"
  );

  my $mq = $self->queue;

  # In RabbitMQ 4.x+, transient non-exclusive queues are deprecated and
  # rejected by default with error 541 (INTERNAL_ERROR). Dynamic per-process
  # queues must be declared as exclusive (exclusive => 1) or durable.
  my $queue_opts = {
    passive     => $self->queue_passive ? 1 : 0,
    durable     => $self->queue_durable ? 1 : 0,
    exclusive   => $self->queue_exclusive ? 1 : 0,
    auto_delete => $self->queue_auto_delete ? 1 : 0,
  };

  my $qn = $mq->queue_declare(
    $self->channel,
    ($self->queue_name || ''),
    $queue_opts
  );

  $self->queue_name($qn);

  $mq->queue_bind(
    $self->channel,
    $self->queue_name,
    $self->exchange_name,
    $self->routing_key,
    {}
  );

  $self->consumer_id(
      $mq->consume(
        $self->channel,
        $self->queue_name
      )
  );

  $self->logger->debug(
    "Started consuming " . $self->queue_name .
    "' (" . $self->routing_key . ") as consumer_id " .
    $self->consumer_id
  );

  return $qn;
}

=head2 destroy_queue - unbind and delete queue (if_unused=>0,if_empty=>0)

   $kmq->destroy_queue;

=cut

sub destroy_queue {
  my ($self) = @_;
  my $mq = $self->queue;

  $self->logger->debug(
    "Destroying queue ('".
    join("','",$self->channel,($self->queue_name ||''),$self->exchange_name,($self->queue_name||'')).
    "')"
  );
  try {
    $mq->queue_unbind(
      $self->channel,
      $self->queue_name,
      $self->exchange_name,
      $self->routing_key,
      {}
    );

    $mq->queue_delete(
      $self->channel,
      $self->queue_name,
      {if_empty => 0, if_unused => 0}
    );
  } catch {
    $self->logger->warning("An error occurred while destroying queue: $_");
  };
}

=head2 reconnect - Try to disconnect and reconnect to rabbitmq

   $kmq->reconnect();

=cut

sub reconnect {
  my ($self) = @_;
  my $mq = $self->queue;

  try {
    $mq->disconnect;
  };

  $self->connect;

  $self->queue_name(q{}) if (($self->queue_name||q{}) =~ /^amq\./);

  try {
    $self->create_queue;
  } catch {
    $self->logger->warn($_);
    if($_ =~ / NOT_FOUND - no exchange /) {
      $self->logger->debug("Trying to setup worker after reconnect");
      # the connection gets automatically disconnect if exchange does not
      # exists, thats why we force connect here
      $self->connect;
      $self->create_queue;
    } else {
      die $_;
    }
  };
}
1;
