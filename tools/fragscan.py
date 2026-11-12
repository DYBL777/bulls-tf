#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""A lint for comment blocks cut in half by editing.

Run from the repository root on the files to check, for example:
    python3 tools/fragscan.py src/*.sol script/*.sol test/*.sol test/fork/*.sol test/gas/*.sol
It exits 1 and lists the suspect lines if it finds any, and refuses to run on no files, so that a
clean result always means some files were read. It reads terminal punctuation rather than a word
list, checks `//` runs as well as `///` runs, and looks for the doubled pivot word a splice leaves.

WHAT IT FLAGS
  ORPHAN CONTINUATION  a comment line opening lower-case beneath a completed sentence
  STUB LINE            a comment line of one or two words that neither opens nor closes a
                       sentence: the residue of a cut that took the middle out
  DANGLING TAIL        the last line of a run ending mid-sentence
  HEADLESS RUN         a `///` run not beginning with a tag, or any run whose first line opens
                       mid-clause
  REPEATED SEAM        the same word ending one line and opening the next, which is what a
                       splice between two versions of a sentence usually leaves behind
  UNCLOSED BRACKET     a comment run with unbalanced ( or [

WHAT IT CANNOT DO. It is a lint over shape, not meaning. A splice whose two halves are each
grammatical passes, and so does a comment that is undamaged but false. Reading is what catches
those. A clean run means no sentence was obviously cut in half, and nothing beyond that.
"""
import re, sys

TERMINAL = ('.', ':', '!', '?', ';', ',', '-', '"', ')', "'")

# Version tokens (v1, v2) and lower-case identifiers (camelCase, snake_case) can open a
# continuation line legitimately; without these the lint reports false positives on clean prose.
VERSION_TOKEN = re.compile(r'^v\d')
LOWER_IDENT   = re.compile(r'^[a-z][A-Za-z0-9]*[A-Z_][A-Za-z0-9_]*$')


def runs(lines):
    """Yield (start_index, [lines]) for each contiguous comment run."""
    i = 0
    while i < len(lines):
        if re.match(r'^\s*(///|//|\*)(?!/)', lines[i]):
            j = i
            while j < len(lines) and re.match(r'^\s*(///|//|\*)(?!/)', lines[j]):
                j += 1
            yield i, lines[i:j]
            i = j
        else:
            i += 1


def body(line):
    return re.sub(r'^\s*(///|//|\*)\s?', '', line).rstrip()


# Lines that are not prose and must not be judged as prose. A section rule, a licence
# identifier or a pragma legitimately ends without a terminator.
BANNER = re.compile(r'^[\s\u2500\u2501=_*#~+.-]*$')
NON_PROSE = re.compile(r'^(SPDX-|pragma\b|solhint\b|forge-lint\b|slither-disable)', re.I)


def is_prose(text):
    if not text or BANNER.match(text) or NON_PROSE.match(text):
        return False
    # A trailing section rule on a titled banner, e.g. "── Views ──────".
    if text.count('\u2500') > 3:
        return False
    return True


def first_word(text):
    return text.split()[0].strip('`,.:;()') if text.split() else ''


def scan(path):
    # forge's inline settings (`/// forge-config: ...`) are directives, not prose; blank them so
    # they neither start nor break a comment run.
    lines = ['' if l.strip().startswith('/// forge-config:') else l
             for l in open(path).read().split('\n')]
    out = []
    for start, run in runs(lines):
        bodies = [body(x) for x in run]
        text = [b.strip() for b in bodies]

        # HEADLESS RUN. For a `///` run solc attaches an untagged block to the next
        # declaration regardless, which is how a note ends up documenting a stranger. For any
        # run, a first line opening mid-clause means the head of a sentence was cut away.
        prose_lines = sum(1 for x in text if is_prose(x) and len(x.split()) >= 4)
        head0 = text[0]
        if head0:
            if (run[0].lstrip().startswith('///') and not head0.startswith('@')
                    and is_prose(head0)):
                out.append((start + 1, 'HEADLESS RUN', head0[:60]))
            elif (head0[:1].islower() and is_prose(head0) and prose_lines >= 2
                  and len(head0.split()) >= 4
                  and not VERSION_TOKEN.match(first_word(head0))
                  and not LOWER_IDENT.match(first_word(head0))
                  and not head0.startswith(('e.g', 'i.e'))):
                out.append((start + 1, 'HEADLESS RUN', head0[:60]))

        # UNCLOSED BRACKET
        joined = ' '.join(bodies)
        if joined.count('(') != joined.count(')') or joined.count('[') != joined.count(']'):
            out.append((start + 1, 'UNCLOSED BRACKET', joined[:60]))

        for k, t in enumerate(text):
            if not t:
                continue
            prev = text[k - 1] if k else ''
            nxt = text[k + 1] if k + 1 < len(text) else ''
            head = first_word(t)

            # DANGLING TAIL. A comment run that simply stops is the commonest residue of a
            # cut, and it is the one shape a lint can call with confidence: prose ends on a
            # terminator. Checked on terminal punctuation alone, since any word can end a cut.
            # Only for a run that is prose: banners, licence lines and short inline labels
            # end without a terminator by design, and judging them buried the real hits.
            if (k == len(text) - 1 and not t.endswith(TERMINAL)
                    and is_prose(t) and len(t.split()) >= 5
                    and (prose_lines >= 2 or text[0][:1].isupper())):
                out.append((start + k + 1, 'DANGLING TAIL', t[-60:]))

            # REPEATED SEAM. Two versions of one sentence welded together usually leave the
            # pivot word twice, once ending the surviving head and once opening the tail.
            if prev and t:
                tail_word = re.sub(r"[^A-Za-z0-9']", '', prev.split()[-1]).lower()
                head_word = re.sub(r"[^A-Za-z0-9']", '', head).lower()
                if tail_word and tail_word == head_word and len(tail_word) > 2:
                    out.append((start + k + 1, 'REPEATED SEAM', prev[-28:] + ' | ' + t[:28]))

            # ORPHAN CONTINUATION
            if (t[:1].islower() and prev.endswith('.')
                    and not LOWER_IDENT.match(head)
                    and not VERSION_TOKEN.match(head)
                    and not t.startswith(('e.g', 'i.e'))):
                out.append((start + k + 1, 'ORPHAN CONTINUATION', t[:60]))

            # STUB LINE
            if (len(t.split()) <= 2 and not t.endswith(TERMINAL) and t[:1].islower()
                    and k not in (0, len(text) - 1)):
                out.append((start + k + 1, 'STUB LINE', t[:60]))
    return out


def main(paths):
    if not paths:
        print("FRAGMENT SCAN: no files given. Pass the files to check, for example src/*.sol.")
        return 2
    bad = []
    for p in paths:
        for ln, kind, txt in scan(p):
            bad.append((p, ln, kind, txt))
    if bad:
        print("FRAGMENT SCAN FAILED:", len(bad), "suspect blocks across", len(paths), "files")
        for p, ln, kind, txt in bad:
            print("  {}:{}  {}  {}".format(p, ln, kind, txt))
        return 1
    print("fragment scan clean across", len(paths), "files")
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
