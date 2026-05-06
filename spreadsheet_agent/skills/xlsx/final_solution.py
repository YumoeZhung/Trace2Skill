import pandas as pd
from openpyxl import load_workbook
from openpyxl.styles import Alignment
import shutil

# Read source data
input_path = '/Users/yumeng/Documents/Projects/trace2skill-official/outputs/v4_reproduce/baseline_test_eval/work/56378_1_56378_init/input.xlsx'
output_path = '/Users/yumeng/Documents/Projects/trace2skill-official/outputs/v4_reproduce/baseline_test_eval/work/56378_1_56378_init/output.xlsx'

# Copy input to output as base
shutil.copy(input_path, output_path)

# Read source data with pandas
df = pd.read_excel(input_path, header=None)

# Find rows where column I (index 8, QUANTITY UNITS) has non-null values
filtered_data = []
for idx in range(4, len(df)):  # Start from row 4 (Excel row 5, after headers at row 3)
    qty_units = df.iloc[idx, 8]
    # Check if not NaN and not empty string
    if pd.notna(qty_units) and str(qty_units).strip() != '':
        # Get all columns C:I (indices 2-8)
        row_data = [df.iloc[idx, i] for i in range(2, 9)]
        filtered_data.append(row_data)

print(f"Found {len(filtered_data)} products with non-empty QUANTITY UNITS")

# Load workbook and update L5:R8 with formulas pointing to source cells
wb = load_workbook(output_path)
sheet = wb.active

output_row = 5
for src_idx, row_data in enumerate(filtered_data):
    if output_row > 8:
        break
    # Source columns C-I map to output columns L-R
    for col_offset, val in enumerate(row_data):
        out_col = chr(76 + col_offset)  # L=76, M=77... R=82
        # Get original source row number
        src_row = 4 + src_idx + 1  # Filtered index + offset (header is row 3, first data is row 4)
        # Actually recompute: find which row this came from
        count = 0
        for idx in range(4, len(df)):
            qty_units = df.iloc[idx, 8]
            if pd.notna(qty_units) and str(qty_units).strip() != '':
                if count == src_idx:
                    src_row = idx + 1  # Convert to 1-based Excel row
                    break
                count += 1
        
        src_col = chr(67 + col_offset)  # C=67, D=68...
        formula = f"={src_col}{src_row}"
        sheet[f"{out_col}{output_row}"] = formula
    output_row += 1

# Apply left alignment to Product column (column M, index 13)
for row in range(5, 9):
    sheet.cell(row=row, column=13).alignment = Alignment(horizontal='left')

# Apply right alignment to columns O:R (columns 15-18)
for col in range(15, 19):  # O=15, P=16, Q=17, R=18
    for row in range(5, 9):
        sheet.cell(row=row, column=col).alignment = Alignment(horizontal='right')

# Save
wb.save(output_path)

# Now verify
wb2 = load_workbook(output_path, data_only=False)
sheet2 = wb2.active
print("\nFormulas written to L5:R8:")
for row in range(5, 9):
    row_data = []
    for col in range(12, 19):
        cell = sheet2.cell(row=row, column=col)
        val = cell.value if cell.value is not None else ''
        row_data.append(f'{chr(64+col)}:{val}')
    print(' | '.join(row_data))

print("Done!")
