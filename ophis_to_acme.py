#!/usr/bin/env python3
import sys, re, argparse

def translate_lines(lines):
    anon_defs = []
    for i, line in enumerate(lines):
        in_string, comment_idx = False, -1
        for j, c in enumerate(line):
            if c == '"':
                in_string = not in_string
            elif c == ';' and not in_string:
                comment_idx = j
                break
        code = line[:comment_idx] if comment_idx != -1 else line
        if re.match(r'^\s*\*(?:\s|$)', code):
            anon_defs.append(i)

    out_lines, current_anon_index = [], -1
    for i, line in enumerate(lines):
        in_string, comment_idx = False, -1
        for j, c in enumerate(line):
            if c == '"':
                in_string = not in_string
            elif c == ';' and not in_string:
                comment_idx = j
                break
                
        if comment_idx != -1:
            code, comment = line[:comment_idx], line[comment_idx:]
        else:
            code, comment = line, ""
            
        if not code.strip():
            out_lines.append(line)
            continue

        if i in anon_defs:
            current_anon_index += 1
            code = re.sub(r'^(\s*)\*(?=\s|$)', rf'\1.anon_{current_anon_index}', code, count=1)
            
        def repl_anon(m):
            instr, operand = m.group(1), m.group(2)
            if operand.startswith('-'):
                target = current_anon_index - (len(operand) - 1)
            elif operand.startswith('+'):
                target = current_anon_index + len(operand)
            else: return m.group(0)
            return f"{instr} .anon_{target}"
            
        code = re.sub(r'\b(bcc|bcs|beq|bmi|bne|bpl|bra|bvc|bvs|jmp)\s+([-+]+)(?=\s|$|;)', repl_anon, code, flags=re.IGNORECASE)

        # Convert Ophis character literals like 'A to 'A'
        parts = code.split('"')
        for k in range(0, len(parts), 2):
            parts[k] = re.sub(r"'([^\s,;\+\-\*\/\(\)\[\]<>#=])", r"'\1'", parts[k])
        code = '"'.join(parts)
        # Convert Ophis square brackets to parentheses
        parts = code.split('"')
        for k in range(0, len(parts), 2):
            parts[k] = parts[k].replace('[', '(').replace(']', ')')
            parts[k] = re.sub(r'(?<!\w)_(\w+)', r'@\1', parts[k])
        code = '"'.join(parts)

        for pattern, repl in [
            (r'\.outfile\s+(.*)', lambda m: f'!to {m.group(1).strip()}, plain'),
            (r'\.word\s+(.*)', lambda m: f'!word {m.group(1).strip()}'),
            (r'([@A-Za-z_]\w*)\s*\.word\s*$', lambda m: f'{m.group(1)} = *\n  * = * + 2'),
            (r'\.byte\s+(.*)', lambda m: f'!text {m.group(1).strip()}' if '"' in m.group(1) else f'!byte {m.group(1).strip()}'),
            (r'\.asciiz\s+(.*)', lambda m: f'!text {m.group(1).strip()}, 0'),
            (r'\.space\s+([@A-Za-z_]\w*)\s*,?\s*(.*)', lambda m: f'{m.group(1)} = *\n    * = * + {m.group(2).strip()}'),
            (r'\.org\s+(.*)', lambda m: f'* = {m.group(1).strip()}'),
            (r'\.checkpc\s+(.*)', lambda m: f'!if * > {m.group(1).strip()} {{ !error "checkpc failed" }}'),
            (r'\.advance\s+([^,]+)(?:,\s*(.*))?', lambda m: f'!fill ({m.group(1).strip()}) - *, {m.group(2).strip()}' if m.group(2) else f'!fill ({m.group(1).strip()}) - *'),
            (r'\.alias\s+([@A-Za-z_]\w*)\s*,?\s*(.*)', lambda m: f'{m.group(1)} = {m.group(2).strip()}'),
            (r'\.assert\s+(.*)', lambda m: f'!if {m.group(1).strip()} {{}} else {{ !error "Assertion failed: {m.group(1).strip()}" }}'),
            (r'\.if\s+(.*)', lambda m: f'!if {m.group(1).strip()} {{'),
            (r'\.endit', lambda m: '}'),
            (r'\.out\s+(.*)', lambda m: f'!warn {m.group(1).strip()}'),
            (r'\.macro\s+([@A-Za-z_]\w*)', lambda m: f'!macro {m.group(1)} {{'),
            (r'\.macend', lambda m: '}'),
            (r'\.invoke\s+([@A-Za-z_]\w*)(?:\s+(.*))?', lambda m: f'+{m.group(1)} {m.group(2).strip()}' if m.group(2) and m.group(2).strip() else f'+{m.group(1)}'),
            (r'`([@A-Za-z_]\w*)(?:\s+(.*))?', lambda m: f'+{m.group(1)} {m.group(2).strip()}' if m.group(2) and m.group(2).strip() else f'+{m.group(1)}'),
            (r'\.data\b.*', lambda m: '; (data removed)'),
            (r'\.text\b.*', lambda m: '; (text removed)'),
            (r'\.scope', lambda m: '; (scope removed)'),
            (r'\.scend', lambda m: '; (scend removed)')
        ]:
            m = re.search(pattern, code, re.IGNORECASE)
            if m: code = code.replace(m.group(0), repl(m))
            
        out_lines.append(code + comment)
    return out_lines

def main():
    parser = argparse.ArgumentParser(description="Convert Ophis assembler source to Acme")
    parser.add_argument("input", help="Input Ophis source file")
    parser.add_argument("output", help="Output Acme source file")
    args = parser.parse_args()
    
    with open(args.input, 'r', encoding='utf-8') as f:
        out_lines = translate_lines(f.readlines())
        
    with open(args.output, 'w', encoding='utf-8') as f:
        f.writelines(out_lines)
            
if __name__ == "__main__":
    main()
