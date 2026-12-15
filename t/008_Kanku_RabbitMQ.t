use strict;
use warnings;

use Test::More tests => 13;
use Log::Log4perl;
use FindBin;

# Initialize logging to /dev/null for clean test output
Log::Log4perl->init("$FindBin::Bin/etc/log_to_dev_null.conf");

require_ok('Kanku::RabbitMQ');

# Test 1: Verify default queue declaration attributes.
# In RabbitMQ 4.x+, transient queues must be exclusive (queue_exclusive => 1)
# to avoid server connection error 541 (INTERNAL_ERROR).
my $kmq = Kanku::RabbitMQ->new();
ok($kmq, 'Created Kanku::RabbitMQ instance');
is($kmq->queue_exclusive, 1, 'Default queue_exclusive is 1 (RabbitMQ 4.x)');
is($kmq->queue_auto_delete, 1, 'Default queue_auto_delete is 1');
is($kmq->queue_durable, 0, 'Default queue_durable is 0');
is($kmq->queue_passive, 0, 'Default queue_passive is 0');

# Test 2: Verify custom queue attributes passed to constructor
my $custom_kmq = Kanku::RabbitMQ->new(
  queue_exclusive   => 0,
  queue_durable     => 1,
  queue_auto_delete => 0,
  queue_passive     => 1,
);
is($custom_kmq->queue_exclusive, 0, 'Custom queue_exclusive is 0');
is($custom_kmq->queue_durable, 1, 'Custom queue_durable is 1');

# Test 3: Verify connect_info propagates queue attributes to child instances
my $info = $kmq->connect_info;
is($info->{queue_exclusive}, 1, 'connect_info includes queue_exclusive');
is($info->{queue_auto_delete}, 1, 'connect_info includes queue_auto_delete');

# Mock class for Net::AMQP::RabbitMQ to verify queue_declare arguments
{
  package Mock::Net::AMQP::RabbitMQ;

  sub new {
    return bless { declared_opts => undef }, shift;
  }

  sub channel_open { 1 }

  sub queue_declare {
    my ($self, $channel, $queue_name, $opts) = @_;
    $self->{declared_channel} = $channel;
    $self->{declared_name}    = $queue_name;
    $self->{declared_opts}    = $opts;
    return $queue_name || 'amq.gen-mock123';
  }

  sub queue_bind { 1 }

  sub consume { 'consumer-tag-1' }
}

# Test 4: Verify create_queue passes exclusive => 1 by default
my $mock_mq = Mock::Net::AMQP::RabbitMQ->new();
$kmq->queue($mock_mq);
my $qn = $kmq->create_queue();

is($qn, 'amq.gen-mock123', 'create_queue returned generated queue name');
is_deeply(
  $mock_mq->{declared_opts},
  {
    passive     => 0,
    durable     => 0,
    exclusive   => 1,
    auto_delete => 1,
  },
  'create_queue passed exclusive => 1 and auto_delete => 1 to queue_declare'
);

# Test 5: Verify create_queue accepts option overrides
$kmq->create_queue(
  exclusive   => 0,
  durable     => 1,
  auto_delete => 0,
);
is_deeply(
  $mock_mq->{declared_opts},
  {
    passive     => 0,
    durable     => 1,
    exclusive   => 0,
    auto_delete => 0,
  },
  'create_queue correctly accepted explicit option overrides'
);

exit 0;
