package Net::Z3950::FOLIO::TransformXML;

use strict;
use warnings;

use File::Spec;
use XML::LibXML;
use XML::LibXSLT;


# Stylesheets are compiled on first use and cached, so that each is
# parsed only once per server process. The cache key is the file the
# stylesheet came from plus its text: the text, because configurations
# are re-read for each session, so an edited stylesheet must not be
# served stale, and because stylesheets passed directly (as in tests)
# have no filename; the filename, because it is the base for resolving
# relative includes, so the same text from two places may compile
# differently.
my %compiled;

# Neither the FOLIO record nor a stylesheet has any business touching
# the network or writing files during a transformation.
my $security = XML::LibXSLT::Security->new();
$security->register_callback(read_net => sub { 0 });
$security->register_callback(write_net => sub { 0 });
$security->register_callback(write_file => sub { 0 });
$security->register_callback(create_dir => sub { 0 });

my %parserOptions = (
    no_network => 1,
    load_ext_dtd => 0,
    expand_entities => 0,
);


sub transformXMLRecord {
    my($cfg, $rec, $comp) = @_;

    return undef if !$cfg->{xmlElementSets};
    my $xsltText = $cfg->{xmlElementSets}->{$comp};
    return undef if !$xsltText;

    my $xsltFile = ($cfg->{_xmlElementSetFiles} || {})->{$comp};

    my $transformed = eval {
	my $stylesheet = _compile($xsltText, $xsltFile);
	my $doc = XML::LibXML->load_xml(string => $rec->prettyXML(), %parserOptions);
	my $result = $stylesheet->transform($doc);
	$stylesheet->output_as_chars($result);
    };
    if ($@) {
	my $err = "$@";
	$err =~ s/\s+at \S+ line \d+\.?\s*$//;
	$err =~ s/\s+$//;
	Net::Z3950::FOLIO::_throw(1, "XSLT transformation '$comp' failed: $err", undef, 1);
    }

    return $transformed;
}


# $xsltFile, if defined, is the name of the file that the stylesheet
# was read from: it is used as the base for resolving relative
# references in xsl:include, xsl:import and document().
#
sub _compile {
    my($xsltText, $xsltFile) = @_;

    my $key = ($xsltFile || '') . "\0" . $xsltText;
    if (!$compiled{$key}) {
	my $xslt = XML::LibXSLT->new();
	$xslt->security_callbacks($security);
	my $styleDoc = XML::LibXML->load_xml(string => $xsltText, %parserOptions,
					     (defined $xsltFile ? (URI => File::Spec->rel2abs($xsltFile)) : ()));
	$compiled{$key} = $xslt->parse_stylesheet($styleDoc);
    }

    return $compiled{$key};
}


use Exporter qw(import);
our @EXPORT_OK = qw(transformXMLRecord);


1;
