# XSLT regression tests

A temporary, self-contained regression-test suite for the XSLT stylesheets in `etc/xslt`.

Every FOLIO inventory record in `input/*.json` is run through every stylesheet in `etc/xslt/*.xsl`, using the same code path as the Z39.50 server (`Record::prettyXML` followed by `TransformXML::transformXMLRecord`). Each result is checked for well-formedness and compared against the corresponding file `expected/<input>.<stylesheet>.xml`.

The expected outputs record the stylesheets' current behaviour, warts and all: they are a baseline for detecting change, not a statement of correctness.

This suite is not run by `make test`, and is not listed in `MANIFEST`.

## Running

From the top-level directory:

	prove -v t/xslt

## Updating the expected outputs

After an intentional change to a stylesheet, an input record or the XSLT processor, review the differences reported by the test run, and then, if they are all as intended, regenerate the expected outputs:

	XSLT_REGENERATE=1 prove t/xslt

## Testing local stylesheets

To test stylesheets that are not part of this distribution (for example a site's own `usmarc` stylesheet), point `XSLT_EXTRA_DIR` at the directory that holds them:

	XSLT_EXTRA_DIR=/path/to/local/xslt prove t/xslt

Its `*.xsl` files are run against the inputs here, plus any in its own `input/*.json` (which are also run through the stylesheets in `etc/xslt`). The expected outputs for any combination involving that directory are kept in its own `expected/` subdirectory, so creating or regenerating them never writes into this distribution:

	XSLT_EXTRA_DIR=/path/to/local/xslt XSLT_REGENERATE=1 prove t/xslt

A convenient place for such a directory is `etc/EXTRAS/xslt`, since `etc/EXTRAS` is already ignored by git (`etc/.gitignore`) and left out of the distribution (`MANIFEST.SKIP`):

	XSLT_EXTRA_DIR=etc/EXTRAS/xslt prove t/xslt

## Input records

* `01-minimal` — only `id`, `hrid` and `title`
* `02-full` — every mapped field, known reference-data IDs, holdings with two items, a staff-only note
* `03-legacy-strings` — the older inventory-storage shape, with plain-string subjects and series
* `04-special-characters` — XML-special characters, diacritics, CJK, Hebrew and mathematical symbols
* `05-empty-values` — nulls and empty lists throughout
* `06-holdings-without-items` — two holdings records, neither with items
* `07-unmapped-reference-data` — reference-data IDs that no stylesheet recognises
* `08-name-and-subject-types` — corporate and meeting contributors, and subjects of several types and sources
* `09-linked-data-source` — an instance created from a linked-data source (source `BIBFRAME`, with `sourceUri`), populating most of the fields mapped by `folio2usmarc`
* `10-bibframe-serial` — a real serial instance created from a linked-data source (source `BIBFRAME`), as returned by inventory storage, with stray whitespace in its OCLC number and the conventional leading blanks in its LCCN
