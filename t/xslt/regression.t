# Temporary regression-test suite for the XSLT stylesheets in etc/xslt
#
# Every FOLIO inventory JSON record in t/xslt/input/*.json is run
# through every stylesheet in etc/xslt/*.xsl, using the same code path
# as the Z39.50 server (JSON -> XML via Record::prettyXML, then
# TransformXML::transformXMLRecord using XML::LibXSLT). Each result is
# checked for well-formedness and compared against the expected output
# in t/xslt/expected/<input>.<stylesheet>.xml
#
# This suite is self-contained and is deliberately NOT run by
# "make test" (which does not descend into subdirectories of t), nor
# listed in MANIFEST. Run it from the top-level directory with:
#
#	prove -v t/xslt
#
# After an intentional change to a stylesheet or input, regenerate the
# expected outputs, then review the changes with "git diff t/xslt":
#
#	XSLT_REGENERATE=1 prove t/xslt
#
# To test stylesheets that are kept outside this distribution (for
# example a site's local "usmarc" stylesheet), point XSLT_EXTRA_DIR at
# the directory that holds them:
#
#	XSLT_EXTRA_DIR=/path/to/local/xslt prove t/xslt
#
# Its *.xsl files are run against the inputs here plus any in its own
# input/*.json subdirectory (which are also run through the stylesheets
# in etc/xslt). The expected output for any combination involving the
# extra directory is kept in its own expected/ subdirectory, which
# XSLT_REGENERATE=1 creates if necessary, so nothing is written here.
#
# Note that the expected outputs record CURRENT behaviour, warts and
# all (for example, folio2usmarc.xsl emits empty subfields for null
# values). They are a baseline for detecting change, not a statement
# of correctness.

use strict;
use warnings;
use FindBin;
use File::Basename qw(basename);
use File::Glob qw(bsd_glob);
use Encode qw(encode_utf8 decode_utf8);
use Cpanel::JSON::XS qw(decode_json);
use XML::Parser;
use Test::More;
use Test::Differences;
oldstyle_diff;

my $ROOT;
BEGIN { $ROOT = "$FindBin::Bin/../.." }
use lib "$ROOT/lib";

use Net::Z3950::FOLIO; # for _throw(), used to report transformation errors
use Net::Z3950::FOLIO::Record;
use Net::Z3950::FOLIO::TransformXML qw(transformXMLRecord);

my $TESTDIR = "$ROOT/t/xslt";
my $REGENERATE = $ENV{XSLT_REGENERATE};
my $EXTRADIR = $ENV{XSLT_EXTRA_DIR};

# Each input and stylesheet is a [ filename, isExtra ] pair
my @inputs = map { [ $_, 0 ] } sort(bsd_glob("$TESTDIR/input/*.json"));
my @stylesheets = map { [ $_, 0 ] } sort(bsd_glob("$ROOT/etc/xslt/*.xsl"));
BAIL_OUT("no input records found in $TESTDIR/input") if !@inputs;
BAIL_OUT("no stylesheets found in $ROOT/etc/xslt") if !@stylesheets;

if ($EXTRADIR) {
    BAIL_OUT("XSLT_EXTRA_DIR '$EXTRADIR' is not a directory") if ! -d $EXTRADIR;
    my @extraStylesheets = sort(bsd_glob("$EXTRADIR/*.xsl"));
    BAIL_OUT("no stylesheets found in XSLT_EXTRA_DIR '$EXTRADIR'") if !@extraStylesheets;
    push @stylesheets, map { [ $_, 1 ] } @extraStylesheets;
    push @inputs, map { [ $_, 1 ] } sort(bsd_glob("$EXTRADIR/input/*.json"));
    mkdir("$EXTRADIR/expected") if $REGENERATE && ! -d "$EXTRADIR/expected";
}

foreach my $ss (@stylesheets) {
    my($stylesheet, $ssIsExtra) = @$ss;
    my $ssName = basename($stylesheet, '.xsl');
    my $xslt = readFile($stylesheet);

    foreach my $in (@inputs) {
	my($input, $inIsExtra) = @$in;
	my $inName = basename($input, '.json');
	my $isExtra = $ssIsExtra || $inIsExtra;
	my $label = ($isExtra ? 'extra: ' : '') . "$inName via $ssName";
	my $expectedDir = $isExtra ? "$EXTRADIR/expected" : "$TESTDIR/expected";
	my $expectedFile = "$expectedDir/$inName.$ssName.xml";

	my $output = transform($xslt, readFile($input));

	if ($output =~ /^ERROR: /) {
	    fail("$label: transformation succeeded");
	} else {
	    my $wellFormed = eval { XML::Parser->new()->parse(encode_utf8($output)); 1 };
	    ok($wellFormed, "$label: output is well-formed XML") or diag($@);
	}

	if ($REGENERATE) {
	    writeFile($expectedFile, $output);
	    pass("$label: regenerated " . basename($expectedFile));
	} elsif (! -e $expectedFile) {
	    fail("$label: expected output exists");
	    diag("missing $expectedFile: run with XSLT_REGENERATE=1 to create it");
	} else {
	    eq_or_diff($output, readFile($expectedFile), "$label: output matches expected");
	}
    }
}

done_testing();


# Transform a JSON record (as a string) with the specified XSLT
# stylesheet (as a string), returning the result with a newline added
# between adjacent elements so that diffs are readable. If the
# transformation fails, the error message is returned instead,
# prefixed by "ERROR: ", so that failures are regression-tested too.
#
sub transform {
    my($xslt, $json) = @_;

    # Use a fresh decode each time, as prettyXML modifies the structure
    my $rec = Net::Z3950::FOLIO::Record->new(undef, 0, decode_json(encode_utf8($json)));
    my $cfg = { xmlElementSets => { test => $xslt } };

    my $res = eval { transformXMLRecord($cfg, $rec, 'test') };
    if ($@) {
	# Errors are thrown as ZOOM::Exception-based diagnostics
	my $err = ref $@ ? $@->addinfo() : $@;
	$err =~ s/ at \S+ line \d+\.?\n?$//;
	return "ERROR: $err\n";
    }

    $res = '' if !defined $res;
    $res =~ s/></>\n</g;
    $res .= "\n" if $res !~ /\n$/;
    return $res;
}


sub readFile {
    my($fileName) = @_;

    open(my $fh, '<:encoding(UTF-8)', $fileName) or die "can't read '$fileName': $!";
    local $/;
    my $data = <$fh>;
    close($fh);
    return $data;
}


sub writeFile {
    my($fileName, $data) = @_;

    open(my $fh, '>:encoding(UTF-8)', $fileName) or die "can't write '$fileName': $!";
    print $fh $data;
    close($fh) or die "can't close '$fileName': $!";
}
