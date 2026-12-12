# Tests for generating a MARC record from FOLIO inventory JSON, via
# the "usmarc" XSLT stylesheet, when there is no corresponding record
# in SRS. See ZF-130.

use strict;
use warnings;
use utf8;
use IO::File;
use Cpanel::JSON::XS qw(decode_json);
use MARC::Record;
use Test::More tests => 13;
use Test::Differences;
oldstyle_diff;

BEGIN { use_ok('Net::Z3950::FOLIO') };

my $SETNAME = 'dummy';
my $INSTANCE_ID = '5bf370e0-8cca-4d9c-82e4-5170ab2a0a39';

# Pretend that SRS has no MARC records for any of the instances
my $srsCalls = 0;
{
    no warnings 'redefine';
    *Net::Z3950::FOLIO::Session::_getSRSRecords = sub { $srsCalls++; return () };
}


# 1. With a "usmarc" stylesheet configured, a MARC record is generated,
#    and the configured MARC holdings are inserted into it
my $args = fetchUSMARC('marcHoldings|marcFromJson');
ok(!defined $args->{ERR_CODE}, 'fetched generated MARC record without error')
    or diag("error $args->{ERR_CODE}: $args->{ERR_STR}");
is($srsCalls, 1, 'tried SRS before generating MARC from JSON');

my $marc = new_from_usmarc MARC::Record($args->{RECORD});
is($marc->subfield('999', 'i'), $INSTANCE_ID, 'generated record carries FOLIO instance ID in 999$i');
ok(defined $marc->field('883'), 'generated record is flagged as machine-generated in 883');
ok(defined $marc->field('952'), 'MARC holdings were inserted into generated record');
my @fields264 = $marc->field('264');
is(scalar(@fields264), 2, 'empty publication statement does not yield an empty 264');

my $expected = readFile('t/data/fetch/marcFromJson1.usmarc');
eq_or_diff($marc->as_formatted() . "\n", $expected, 'generated MARC record matched expected value');


# 2. Without a "usmarc" stylesheet, generation fails with a diagnostic
$args = fetchUSMARC('marcHoldings');
is($args->{ERR_CODE}, 25, 'no "usmarc" stylesheet yields diagnostic 25');
like($args->{ERR_STR}, qr/usmarc/, 'diagnostic mentions missing "usmarc" transformation');


# 3. With noMarcFromJson, the absence of an SRS record is an error
$args = fetchUSMARC('marcHoldings|marcFromJson|noMarcFromJson');
is($args->{ERR_CODE}, 1, 'noMarcFromJson yields diagnostic 1');
is($args->{ERR_STR}, 'missing MARC record', 'diagnostic reports missing MARC record');
ok($args->{SUR_FLAG}, 'missing MARC record is a surrogate diagnostic');


# Make a session for the specified database-name (with filters),
# populate it with a single-record result-set whose record has no SRS
# MARC record, and fetch that record in USMARC format. Returns the
# fetch-handler's argument hash, containing the record or error.
#
sub fetchUSMARC {
    my($dbname) = @_;

    my $server = new Net::Z3950::FOLIO('t/data/config/foo');
    my $session = $server->getSession($dbname);

    my $rs = new Net::Z3950::FOLIO::ResultSet($session, $SETNAME, 'title=gladys');
    $rs->totalCount(1);
    my $instance = decode_json(readFile('t/data/fetch/input-instance-nosrs.json'));
    $instance->{holdingsRecords2} = [ decode_json(readFile('t/data/fetch/input-inventory1.json')) ];
    $rs->insertRecords(0, [ $instance ]);
    $session->{resultsets} = { $SETNAME => $rs };

    my $args = {
	HANDLE => $session,
	SETNAME => $SETNAME,
	OFFSET => 1,
	REQ_FORM => Net::Z3950::FOLIO::FORMAT_USMARC,
	COMP => 'F',
    };

    # XML::XSLT prints harmless "get-node-from-path" warnings directly
    # to STDERR for every comparison in the stylesheet, so silence them
    open(my $savedStderr, '>&', \*STDERR) or die "can't dup STDERR: $!";
    open(STDERR, '>', '/dev/null') or die "can't redirect STDERR: $!";
    eval { Net::Z3950::FOLIO::_fetch_handler_wrapper($args) };
    my $err = $@;
    open(STDERR, '>&', $savedStderr) or die "can't restore STDERR: $!";
    die $err if $err;

    return $args;
}


sub readFile {
    my($fileName) = @_;

    my $fh = IO::File->new();
    $fh->open("<$fileName") or die "can't read '$fileName': $!";
    my $data = join('', <$fh>);
    $fh->close();
    return $data;
}
