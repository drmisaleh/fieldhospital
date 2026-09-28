"""Generates assets/lexicon/en_words.txt, the general English half of the
spellchecker's lexicon, from SCOWL (the English Speller Database).

    python3 tool/gen_english_lexicon.py assets/lexicon

or, from a list already downloaded with the URL below:

    python3 tool/gen_english_lexicon.py assets/lexicon scowl60.txt

Size 60 is the size ordinary spellcheckers use. Both US and British spellings
are kept (-ise and -ize alike), because a field hospital's staff write both:
haemorrhage and hemorrhage, oedema and edema must each pass.

Generated once and committed, not at build time: the list should only change
when someone decides it should. Clinical vocabulary does not come from here —
it lives in assets/lexicon/clinical_terms.txt, which is reviewed by hand.

The SCOWL notice is written to SCOWL-LICENSE.txt beside the list; its licence
requires the notice to travel with the words.
"""
import pathlib
import re
import sys
import urllib.request

URL = (
    'http://app.aspell.net/create?max_size=60'
    '&spelling=US&spelling=GBs&spelling=GBz&max_variant=0'
    '&diacritic=strip&special=hacker&special=roman-numerals'
    '&download=wordlist&encoding=utf-8&format=inline'
)

# Lower case letters with, at most, internal apostrophes: don't, o'clock.
WORD = re.compile(r"^[a-z]+(?:'[a-z]+)*$")

out_dir = pathlib.Path(sys.argv[1])
if len(sys.argv) > 2:
    raw = pathlib.Path(sys.argv[2]).read_text(encoding='utf-8')
else:
    with urllib.request.urlopen(URL) as response:
        raw = response.read().decode('utf-8')

header, sep, body = raw.partition('\n---\n')
if not sep:
    sys.exit('No "---" line between the SCOWL notice and the words.')

words = set()
for line in body.splitlines():
    word = line.strip().replace('’', "'").lower()
    # Possessives are left to the checker, which strips a trailing 's
    # before it looks a word up; keeping them would double the list.
    if word.endswith("'s"):
        continue
    if WORD.match(word):
        words.add(word)

out_dir.mkdir(parents=True, exist_ok=True)
(out_dir / 'en_words.txt').write_text('\n'.join(sorted(words)) + '\n', encoding='utf-8')
(out_dir / 'SCOWL-LICENSE.txt').write_text(header.strip() + '\n', encoding='utf-8')
print(f'{len(words)} words')
