---
name: Spreadsheet Manipulation
description: Expertise in reading, writing, and manipulating spreadsheet files (Excel, CSV) using Python (pandas, openpyxl) and bash utilities for data processing tasks.
---

# Spreadsheet Manipulation Skill

## Overview
This skill enables the agent to interact with tabular data stored in spreadsheet formats. It covers reading, writing, transforming, and analyzing data within `.xlsx`, `.csv`, and related formats. The agent prioritizes data integrity, performance, and correct handling of formulas and formatting where required.

## Core Tool Selection

### Python Libraries
- **Pandas**: Preferred for data analysis, aggregation, filtering, and bulk transformations. Reads values directly (formulas are evaluated).
- **OpenPyXL**: Preferred when preserving cell-level formatting, comments, or writing raw formulas is necessary. Slower than pandas for large datasets.
- **CSV Module**: Native Python module for lightweight CSV handling without external dependencies.

### Bash Utilities
- **File Management**: Moving, copying, renaming, and checking existence of files (`mv`, `cp`, `ls`, `test`).
- **CSV Processing**: Using tools like `csvkit` or `awk` for quick inspections or transformations if installed, otherwise relying on Python.
- **Environment Checks**: Verifying Python environment availability and library installation status.

## Workflow Guidelines

### 1. Reading Files
- **Excel (.xlsx)**: Use `pd.read_excel()` for data extraction. Specify `sheet_name` explicitly to avoid ambiguity.
- **CSV**: Use `pd.read_csv()` with explicit `dtype` specifications where possible to prevent type inference errors.
- **Large Files**: If memory is a concern, use chunking (`chunksize`) in pandas or stream processing.

### 2. Writing Files
- **Preserve Formulas**: If the source file contains formulas that must remain editable, use `openpyxl` to copy the workbook and modify cells directly rather than re-exporting via pandas.
- **Overwrite Safety**: Always check if a target file exists. If overwriting, create a backup or confirm with the user unless instructed otherwise.
- **Index Handling**: Explicitly set `index=False` when saving to CSV/Excel unless row indices are meaningful data.

### 3. Data Manipulation
- **Type Coercion**: Enforce data types (e.g., dates, integers) immediately after loading to prevent downstream errors.
- **Missing Values**: Identify nulls (`NaN`, `None`) and decide whether to drop, fill, or flag them based on task requirements.
- **Encoding**: Handle character encoding (UTF-8, Latin-1) explicitly when reading/writing to avoid corruption.

## Common Patterns & Examples

### Basic Load and Save (Pandas)
```python
import pandas as pd

# Read
df = pd.read_excel('input.xlsx', sheet_name='Sheet1')

# Transform
df['Total'] = df['Price'] * df['Quantity']
df = df.dropna(subset=['Total'])

# Write
df.to_excel('output.xlsx', index=False)
```

### Preserving Formulas (OpenPyXL)
```python
from openpyxl import load_workbook

wb = load_workbook('template.xlsx')
ws = wb.active
ws['C1'] = '=A1+B1' # Write formula string
wb.save('result.xlsx')
```

### Bash File Verification
```bash
if [ -f "data.xlsx" ]; then
    echo "File exists"
else
    echo "File not found"
fi
```

## Best Practices

1.  **Temporary Files**: When performing complex edits, write to a temporary file first. Only replace the original upon successful completion.
2.  **Error Handling**: Wrap file operations in try-except blocks to catch `FileNotFoundError`, `PermissionError`, or `ValueError`.
3.  **Memory Management**: For very large spreadsheets (>100k rows), consider converting to Parquet or SQLite intermediate formats before final export.
4.  **Date Handling**: Excel stores dates as floats. Ensure `pd.read_excel()` parses dates correctly using `parse_dates` argument.
5.  **Sheet Names**: Validate sheet names exist before accessing them to avoid runtime crashes.

## Common Pitfalls

| Pitfall | Mitigation |
| :--- | :--- |
| **Formula Loss** | Pandas saves calculated values, not formulas. Use OpenPyXL if formulas must persist. |
| **Cell Merging** | Merged cells often cause alignment issues in pandas. Unmerge or handle multi-index carefully. |
| **Hidden Rows** | Standard read methods include hidden rows. Filter logic must account for visible-only requirements if strict. |
| **Locking** | Do not attempt to read/write a file that is currently open in another application (e.g., MS Excel). |
| **Number Formatting** | Scientific notation may appear for long IDs. Force string dtype (`dtype=str`) for ID columns. |

## Security Considerations
- Never execute macros embedded in Excel files.
- Sanitize filenames to prevent path traversal attacks when constructing file paths dynamically.
- Avoid hardcoding sensitive credentials in scripts; use environment variables.
