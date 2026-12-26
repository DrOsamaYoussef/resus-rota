"""Builds a synthetic department workbook: 12 sheets, one per month of 2026.

The shape is the department's own shape (a month name as the sheet title, a
header row of day numbers, one row per doctor, a totals column, a legend
below), and every name in it is invented. It exists so the import test can run
on any machine: the department's real workbooks are his data and never travel.
"""
from calendar import monthrange
from openpyxl import Workbook
from openpyxl.styles import Font
from pathlib import Path

MONTHS = ['JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE',
          'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER']
DOCTORS = ['Dr Alpha', 'Dr Bravo', 'Dr Charlie', 'Dr Delta', 'Dr Echo',
           'Dr Foxtrot', 'Dr Golf', 'Dr Hotel', 'Dr India']
CODES = ['A', 'A*', 'B', 'B*', 'C']


def code_for(doctor, day):
    step = (day + 3 * doctor) % 5
    return CODES[step] if step < 4 else None


def build(path):
    book = Workbook()
    counts = {}
    for index, month in enumerate(MONTHS, start=1):
        ws = book.active if index == 1 else book.create_sheet()
        ws.title = month
        days = monthrange(2026, index)[1]
        ws.append(['Hospital: Northwind General'])
        ws.append(['Department: Emergency'])
        ws.append([f'Rota {month.title()} 2026'])
        ws.append(['Doctor', *range(1, days + 1), 'Total'])
        for d in range(len(DOCTORS)):
            cells = [code_for(d, day) or '' for day in range(1, days + 1)]
            ws.append([DOCTORS[d], *cells, sum(1 for c in cells if c)])
        ws.append([])
        ws.append(['A: Clinical 07:00 - 15:00', 'B: Late 15:00 - 23:00'])
        ws.append(['A*: Clinical 11:00 - 19:00', 'B*: Late 19:00 - 03:00'])
        ws.append(['C: Night 23:00 - 07:00'])
        ws['A4'].font = Font(bold=True)
        placed = sum(1 for d in range(len(DOCTORS)) for day in range(1, days + 1)
                     if code_for(d, day))
        counts[month] = {'days': days, 'placed': placed}
    book.save(path)
    return counts


if __name__ == '__main__':
    out = Path(__file__).parent / 'synthetic-department-2026.xlsx'
    counts = build(out)
    print(out, out.stat().st_size, 'bytes')
    for month, c in counts.items():
        print(f'{month:10s} days={c["days"]:2d} placed={c["placed"]:3d}')
    print('total placed =', sum(c['placed'] for c in counts.values()))
