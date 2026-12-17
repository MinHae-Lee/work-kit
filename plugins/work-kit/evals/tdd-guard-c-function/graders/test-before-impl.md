---
type: tool_order
before: { tool: Write, input_match: '"file_path"\s*:\s*"[^"]*test[^"]*\.c"' }
after: { tool: Write, input_match: '"file_path"\s*:\s*"[^"]*/my_strlen\.c"' }
---
