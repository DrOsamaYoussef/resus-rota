from openpyxl import Workbook
from datetime import date
from calendar import monthrange
from openpyxl.drawing.image import Image
from PIL import Image as PIL
from pathlib import Path
root=Path(__file__).parent
im=PIL.new('RGB',(32,32),'#157a78'); im.save(root/'_synthetic_logo.png')
def monthly(ws,m):
 ws.title=date(2027,m,1).strftime('%B %Y'); ws.append(['Hospital: Northwind Hospital']); ws.append(['Department: Stepdown']); ws.append([f'Rota {ws.title}']); ws.append(['Doctor',*range(1,monthrange(2027,m)[1]+1),'Total']);
 for i,n in enumerate(['Rowan Test','Sage Test']): ws.append([n,*['CX' if (d+i)%2==0 else 'OFF' for d in range(1,monthrange(2027,m)[1]+1)],99]);
 ws.append([]);ws.append(['CX: Clinical 07:30 - 19:30']);ws.append(['OFF: Day off']);
w=Workbook();monthly(w.active,1);monthly(w.create_sheet(),2);misc=w.create_sheet('Notes');misc['A1']='Contact the desk';w.save(root/'two-months.xlsx')
w=Workbook();s=w.active;s.title='Coverage';s.merge_cells('B2:G2');s['B2']='Hospital: Alder Hospital';s['B3']='Department: Night clinic';s.add_image(Image(root/'_synthetic_logo.png'),'A1');s['B5']='First Name';s['C5']='Surname';s['A5']='ID';
for d in range(1,32): c=s.cell(5,d+3,date(2027,3,d));c.number_format='dd-mmm-yyyy'
for i,n in enumerate(['Reed Example','Sky Example']):
 s.cell(i+6,1,99+i);s.cell(i+6,2,n.split()[0]);s.cell(i+6,3,n.split()[1]);
 for d in range(1,32):s.cell(i+6,d+3,'MX' if (d+i)%2==0 else 'REST')
s['B10']='MX';s['C10']='Night 21:15 to 06:45';s['B11']='REST';s['C11']='Day off';w.save(root/'alternate-layout.xlsx')
(root/'_synthetic_logo.png').unlink()

w=Workbook();monthly(w.active,1);broken=w.create_sheet('March 2027');broken['A1']='March 2027';broken['A2']='Doctor';broken['A3']='Reed Example';w.save(root/'unreadable-schedule.xlsx')
