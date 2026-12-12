# Temporary regression-test suite for the XSLT stylesheets in etc/xslt
#
# Every FOLIO inventory JSON record in t/xslt/input/*.json is run
# through every stylesheet in etc/xslt/*.xsl, using the same code path
# as the Z39.50 server (JSON -> XML via Record::prettyXML, then
# TransformXML::transformXMLRecord using XML::XSLT). Each result is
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
# Note that the expected outputs record CURRENT behaviour, warts and
# all (for example, folio2marcxml.xsl and folio2opac.xsl produce empty
# <leader> elements, because XML::XSLT does not support string literals
# in xsl:value-of). They are a baseline for detecting change, not a
# statement of correctness.

use strict;
use warnings;
use FindBin;
use File::Basename qw(basename);
use Encode qw(encode_utf8 decode_utf8);
use Cpanel::JSON::XS qw(decode_json);
use XML::Parser;
use Test::More;
use Test::Differences;
oldstyle_diff;

my $ROOT;
BEGIN { $ROOT = "$FindBin::Bin/../.." }
use lib "$ROOT/lib";

use Net::Z3950::FOLIO::Record;
use Net::Z3950::FOLIO::TransformXML qw(transformXMLRecord);

my $TESTDIR = "$ROOT/t/xslt";
my $REGENERATE = $ENV{XSLT_REGENERATE};

my @inputs = sort glob("$TESTDIR/input/*.json");
my @stylesheets = sort glob("$ROOT/etc/xslt/*.xsl");
BAIL_OUT("no input records found in $TESTDIR/input") if !@inputs;
BAIL_OUT("no stylesheets found in $ROOT/etc/xslt") if !@stylesheets;

foreach my $stylesheet (@stylesheets) {
    my $ssName = basename($stylesheet, '.xsl');
    my $xslt = readFile($stylesheet);

    foreach my $input (@inputs) {
	my $inName = basename($input, '.json');
	my $label = "$inName via $ssName";
	my $expectedFile = "$TESTDIR/expected/$inName.$ssName.xml";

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

    # XML::XSLT prints harmless "get-node-from-path" warnings directly
    # to STDERR for every comparison in a stylesheet, so silence them
    open(my $savedStderr, '>&', \*STDERR) or die "can't dup STDERR: $!";
    open(STDERR, '>', '/dev/null') or die "can't redirect STDERR: $!";
    my $res = eval { transformXMLRecord($cfg, $rec, 'test') };
    my $err = $@;
    open(STDERR, '>&', $savedStderr) or die "can't restore STDERR: $!";

    if ($err) {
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
