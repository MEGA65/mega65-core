#!/usr/bin/env python3
"""
Ophis to Acme Assembler Source Converter

Converts Ophis assembler source files to equivalent Acme assembler source files.
Prioritized features:
- .outfile -> !to ..., plain
- .word -> !word
- .byte -> !byte (or !text if string literals are present)
- .asciiz -> !text ..., 0
- .space label size -> label = * \\n !skip size
- .org -> * =
- .checkpc -> !if * > ... { !error ... }
- .advance -> !fill ...
- .alias -> label = ...
- .assert -> !if ... {} else { !error ... }
- .if / .endit -> !if ... { / }
- .out -> !warn
- .macro / .macend -> !macro ... { / }
- .scope / .scend -> removed

Note:
Ophis features like automatic expansion of branches to long branches are NOT translated,
as Acme requires manual annotations for these. Some advanced macro usage or
complex scopes will also require manual translation.
"""

import sys
import re
import argparse

def translate_line(line):
    # Extract comment to avoid translating inside comments
    in_string = False
    string_char = None
    comment_idx = -1
    for i, c in enumerate(line):
        if (c == '"' or c == "'") and not in_string:
            in_string = True
            string_char = c
        elif c == string_char and in_string:
            in_string = False
            string_char = None
        elif c == ';' and not in_string:
            comment_idx = i
            break
            
    if comment_idx != -1:
        code = line[:comment_idx]
        comment = line[comment_idx:]
    else:
        code = line
        comment = ""
        
    if not code.strip():
        return line # Only comment or whitespace

    # Translation rules
    
    m = re.search(r'\.outfile\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!to {m.group(1).strip()}, plain')

    m = re.search(r'\.word\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!word {m.group(1).strip()}')
        
    m = re.search(r'\.byte\s+(.*)', code, re.IGNORECASE)
    if m:
        args = m.group(1).strip()
        if '"' in args or "'" in args:
            code = code.replace(m.group(0), f'!text {args}')
        else:
            code = code.replace(m.group(0), f'!byte {args}')
        
    m = re.search(r'\.asciiz\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!text {m.group(1).strip()}, 0')
        
    m = re.search(r'\.space\s+([A-Za-z_]\w*)\s*,?\s*(.*)', code, re.IGNORECASE)
    if m:
        label = m.group(1)
        size = m.group(2).strip()
        code = code.replace(m.group(0), f'{label} = *\n    !skip {size}')
        
    m = re.search(r'\.org\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'* = {m.group(1).strip()}')
        
    m = re.search(r'\.checkpc\s+(.*)', code, re.IGNORECASE)
    if m:
        addr = m.group(1).strip()
        code = code.replace(m.group(0), f'!if * > {addr} {{ !error "checkpc failed" }}')
        
    m = re.search(r'\.advance\s+([^,]+)(?:,\s*(.*))?', code, re.IGNORECASE)
    if m:
        addr = m.group(1).strip()
        fill = m.group(2)
        if fill:
            code = code.replace(m.group(0), f'!fill ({addr}) - *, {fill.strip()}')
        else:
            code = code.replace(m.group(0), f'!fill ({addr}) - *')
            
    m = re.search(r'\.alias\s+([A-Za-z_]\w*)\s*,?\s*(.*)', code, re.IGNORECASE)
    if m:
        label = m.group(1)
        val = m.group(2).strip()
        code = code.replace(m.group(0), f'{label} = {val}')
        
    m = re.search(r'\.assert\s+(.*)', code, re.IGNORECASE)
    if m:
        cond = m.group(1).strip()
        code = code.replace(m.group(0), f'!if {cond} {{}} else {{ !error "Assertion failed: {cond}" }}')
        
    m = re.search(r'\.if\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!if {m.group(1).strip()} {{')
        
    m = re.search(r'\.endit', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), '}')
        
    m = re.search(r'\.out\s+(.*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!warn {m.group(1).strip()}')
        
    m = re.search(r'\.macro\s+([A-Za-z_]\w*)', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), f'!macro {m.group(1)} {{')
        
    m = re.search(r'\.macend', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), '}')
        
    m = re.search(r'\.invoke\s+([A-Za-z_]\w*)(?:\s+(.*))?', code, re.IGNORECASE)
    if m:
        args = m.group(2)
        if args and args.strip():
            code = code.replace(m.group(0), f'+{m.group(1)} {args.strip()}')
        else:
            code = code.replace(m.group(0), f'+{m.group(1)}')

    m = re.search(r'`([A-Za-z_]\w*)(?:\s+(.*))?', code)
    if m:
        args = m.group(2)
        if args and args.strip():
            code = code.replace(m.group(0), f'+{m.group(1)} {args.strip()}')
        else:
            code = code.replace(m.group(0), f'+{m.group(1)}')

    m = re.search(r'\.scope', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), '; (scope removed)')
        
    m = re.search(r'\.scend', code, re.IGNORECASE)
    if m:
        code = code.replace(m.group(0), '; (scend removed)')
        
    # Put comment back
    return code + comment

def main():
    parser = argparse.ArgumentParser(description="Convert Ophis assembler source to Acme")
    parser.add_argument("input", help="Input Ophis source file")
    parser.add_argument("output", help="Output Acme source file")
    
    args = parser.parse_args()
    
    try:
        with open(args.input, 'r', encoding='utf-8') as f_in:
            lines = f_in.readlines()
    except FileNotFoundError:
        print(f"Error: Input file '{args.input}' not found.")
        sys.exit(1)
        
    with open(args.output, 'w', encoding='utf-8') as f_out:
        for line in lines:
            f_out.write(translate_line(line))
            
if __name__ == "__main__":
    main()
