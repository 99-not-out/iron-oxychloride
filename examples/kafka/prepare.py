"""prepare.py DIR: makes a copy of kafka-rust, in DIR, one that clrust compiles.

clrust runs no build script and no procedural macro. kafka-rust has one of
each, and neither does much:

- build.rs looks for the version of OpenSSL, which is not used here. It goes.
- `#[derive(Error)]`, of the crate `thiserror`, writes how the one enum of
  src/error.rs is shown, and what it is made from. This writes that out: it
  reads the `#[error("..")]` and the `#[from]` of each variant, and puts the
  impls that they stand for at the end of the file.

And it mends a mistake of the client's, which loses messages under rustc as
well: the iterator over what a poll brought takes a partition with nothing
in it for the end of the topic. It is to go on to the next, so an `if let`
is made a `while let`.

A copy that was made ready already is left as it is."""

import os
import re
import sys


def variants(body):
    """The variants of the enum with this BODY: (cfg, message, name, fields),
    where fields are (name or None, type, whether it is `#[from]`)."""
    found = []
    pattern = re.compile(
        r'((?:\s*(?:///[^\n]*|#\[[^\n]*\])\n)*)'        # comments and attributes
        r'\s*(\w+)\s*(\([^\n]*\)|\{[^}]*\})?\s*,')      # Name(..), or Name { .. }, or Name
    for attributes, name, fields in pattern.findall(body):
        cfg = re.search(r'#\[cfg\(.*\)\]', attributes)
        message = re.search(r'#\[error\((.*)\)\]', attributes)
        parts = []
        if fields.startswith('('):
            source = '#[from]' in fields
            parts = [(None, fields[1:-1].replace('#[from]', '').strip(), source)]
        elif fields:
            parts = [(field, None, False) for field in re.findall(r'(\w+)\s*:', fields)]
        found.append((cfg.group(0) + ' ' if cfg else '', message.group(1), name, parts))
    return found


def impls(body):
    """What `#[derive(Error)]` stands for, for the enum with this BODY."""
    shown, sources, froms = [], [], []
    for cfg, message, name, parts in variants(body):
        if parts and parts[0][0]:
            pattern = 'Error::%s { %s }' % (name, ', '.join(field for field, _, _ in parts))
        else:
            pattern = 'Error::%s%s' % (name, '(inner)' if parts else '')
        if message == 'transparent':
            shown.append('%s%s => std::fmt::Display::fmt(inner, f),' % (cfg, pattern))
            sources.append('%s%s => std::error::Error::source(inner),' % (cfg, pattern))
        else:
            shown.append('%s%s => write!(f, %s),' % (cfg, pattern, message.replace('{0', '{inner')))
        for _, type_, source in parts:
            if source:
                froms.append('%simpl From<%s> for Error {\n    fn from(inner: %s) -> Self {\n'
                             '        Error::%s(inner)\n    }\n}\n'
                             % (cfg.replace(')] ', ')]\n'), type_.replace('Self', 'Error'),
                                type_.replace('Self', 'Error'), name))
    return ('\n// What `#[derive(Error)]` writes, written out by examples/kafka/prepare.py of clrust.\n\n'
            'impl std::fmt::Display for Error {\n'
            '    fn fmt(&self, f: &mut std::fmt::Formatter<\'_>) -> std::fmt::Result {\n'
            '        match self {\n            %s\n        }\n    }\n}\n\n'
            'impl std::error::Error for Error {\n'
            '    fn source(&self) -> Option<&(dyn std::error::Error + \'static)> {\n'
            '        match self {\n            %s\n            _ => None,\n        }\n    }\n}\n\n%s'
            % ('\n            '.join(shown), '\n            '.join(sources), '\n'.join(froms)))


def main(top):
    script = os.path.join(top, 'build.rs')
    if os.path.exists(script):
        os.remove(script)

    manifest = os.path.join(top, 'Cargo.toml')
    text = open(manifest).read()
    open(manifest, 'w').write(re.sub(r'(?m)^thiserror = .*\n', '', text))

    consumer = os.path.join(top, 'src', 'consumer', 'mod.rs')
    text = open(consumer).read()
    text, found = re.subn(r'\b(?:if|while) let (Some\(\w+\) = self\.partitions\b)', r'while let \1', text)
    if found != 1:
        sys.exit('prepare.py: src/consumer/mod.rs is not as it was: is this another version of kafka-rust?')
    open(consumer, 'w').write(text)

    errors = os.path.join(top, 'src', 'error.rs')
    text = open(errors).read()
    if 'use thiserror::Error;\n' not in text:
        return
    enum = re.search(r'#\[derive\(Debug, Error\)\]\npub enum Error \{\n(.*?)\n\}\n', text, re.S)
    if not enum:
        sys.exit('prepare.py: src/error.rs is not as it was: is this another version of kafka-rust?')
    plain = re.sub(r'(?m)^ *#\[error\(.*\)\]\n', '', enum.group(1)).replace('#[from] ', '')
    text = (text[:enum.start()] + '#[derive(Debug)]\npub enum Error {\n' + plain + '\n}\n'
            + text[enum.end():] + impls(enum.group(1)))
    open(errors, 'w').write(text.replace('use thiserror::Error;\n', ''))


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit('usage: prepare.py DIR')
    main(sys.argv[1])
