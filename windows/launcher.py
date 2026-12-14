"""Portable Windows frontend. The engine runs in its own child process."""
import json, os, sys, subprocess, uuid, traceback
from pathlib import Path
ROOT=Path(__file__).resolve().parent
DATA=Path(os.environ['LOCALAPPDATA'])/'Phillip II'
DATA.mkdir(exist_ok=True)
sys.stdout=sys.stderr=open(DATA/'launcher.log','w',encoding='utf-8',buffering=1)
import tkinter as tk
from tkinter import ttk, filedialog, messagebox

def read(file):
    try: return json.loads(file.read_text(encoding='utf-8-sig'))
    except (OSError, ValueError): return {}

SLIPPI=Path(os.environ['APPDATA'])/'Slippi Launcher'
catalog=read(ROOT/'index.json')['models']
prefs=read(DATA/'settings.json')
red='#ff3d51'
bg='#101013'
card='#201e23'
muted='#c6c1c5'
labels={'CPTFALCON':'Captain Falcon','YLINK':'Young Link','DOC':'Dr. Mario','DK':'Donkey Kong','POPO':'Ice Climbers','GAMEANDWATCH':'Mr. Game & Watch'}
def label(key): return labels.get(key,key.title())
def config():
    settings=read(SLIPPI/'Settings').get('settings',{})
    folder=SLIPPI/('netplay-beta' if settings.get('useNetplayBeta') else 'netplay')
    exe=next((folder/n for n in ['Slippi_Dolphin.exe','Slippi Dolphin.exe','Dolphin.exe'] if (folder/n).is_file()),folder/'Slippi Dolphin.exe')
    return str(exe),settings.get('isoPath') or '',str(folder/'User')

def button(parent,text,cmd,primary=False):
    return tk.Button(parent,text=text,command=cmd,relief='flat',bg=red if primary else '#38343b',fg='white',
                     activebackground='#ab1933',activeforeground='white',font=('Segoe UI',10,'bold'),padx=16,pady=5,cursor='hand2')
def text(parent,value,large=False):
    return tk.Label(parent,text=value,bg=parent['bg'],fg='white' if large else muted,font=('Segoe UI',15 if large else 10,'bold' if large else 'normal'))

class App:
    process=None
    closing=False
    stopped=False
    def __init__(self,win):
        self.win=win
        win.title('Phillip II  •  Local play')
        win.geometry('940x570')
        win.minsize(900,540)
        win.configure(bg=bg)
        win.protocol('WM_DELETE_WINDOW',self.close)
        style=ttk.Style()
        style.theme_use('clam')
        style.configure('Treeview',background=card,fieldbackground=card,foreground='white',rowheight=32,font=('Segoe UI',10),borderwidth=0)
        style.configure('Treeview.Heading',background='#353239',foreground='white',font=('Segoe UI',10,'bold'))
        style.map('Treeview',background=[('selected','#921831')])
        style.configure('Horizontal.TProgressbar',background=red,troughcolor='#373339',borderwidth=0)
        head=tk.Frame(win,bg='#490915',padx=22,pady=16)
        head.pack(fill='x')
        text(head,'PHILLIP II',True).pack(side='left')
        self.play=button(head,'▶   PLAY',self.toggle,True)
        self.play.pack(side='left',padx=24)
        self.settings=button(head,'Settings',self.edit)
        self.settings.pack(side='right')
        self.profile=text(head,'')
        self.profile.pack(side='right',padx=16)
        self.show_code()
        footer=tk.Frame(win,bg=bg,padx=20,pady=12)
        footer.pack(side='bottom',fill='x')
        self.status=text(footer,'Ready for local play')
        self.status.pack(side='left')
        button(footer,'Launch log',self.logs).pack(side='right')
        self.bar=ttk.Progressbar(footer,length=195,maximum=100)
        self.bar.pack(side='right',padx=14)
        body=tk.Frame(win,bg=bg,padx=20,pady=12)
        body.pack(fill='both',expand=True)
        left=tk.Frame(body,bg=card,padx=20,pady=16)
        left.pack(side='left',fill='y',padx=(0,14))
        text(left,'AI opponent',True).pack(anchor='w')
        self.vars={}
        self.boxes={}
        for key,title,default in [('ai','AI character','Fox'),('matchup','Trained against','Any'),('delay','Reaction delay','All')]:
            text(left,title).pack(anchor='w',pady=(16,4))
            v=self.vars[key]=tk.StringVar(value=prefs.get(key,default))
            box=self.boxes[key]=ttk.Combobox(left,textvariable=v,state='readonly',font=('Segoe UI',11),width=22)
            box.pack(fill='x')
            box.bind('<<ComboboxSelected>>',self.refresh)
        text(left,'Port 1  ·  You\nPort 2  ·  Phillip\nSlippi input delay  ·  2 frames').pack(anchor='w',pady=25)
        right=tk.Frame(body,bg=card,padx=14,pady=12)
        right.pack(side='left',fill='both',expand=True)
        text(right,'Skill level',True).pack(anchor='w',pady=(0,10))
        self.summary=text(right,'')
        self.summary.pack(side='bottom',anchor='w',pady=8)
        self.table=ttk.Treeview(right,columns=('Model','File','Delay','Rating'),show='headings',selectmode='browse')
        for name,width in zip(('Model','File','Delay','Rating'),(220,145,68,65)):
            self.table.heading(name,text=name)
            self.table.column(name,width=width,anchor='w' if name=='Model' else 'center')
        scroll=ttk.Scrollbar(right,command=self.table.yview)
        scroll.pack(side='right',fill='y')
        self.table.configure(yscrollcommand=scroll.set)
        self.table.pack(fill='both',expand=True)
        self.table.bind('<<TreeviewSelect>>',self.choose)
        self.refresh()

    def show_code(self):
        user=read(Path(config()[2])/'Slippi/user.json')
        self.profile.config(text=prefs.get('code') or user.get('connectCode') or 'Local player')

    def save(self):
        prefs.update({k:v.get() for k,v in self.vars.items()})
        (DATA/'settings.json').write_text(json.dumps(prefs),encoding='utf-8')

    def edit(self):
        pop=tk.Toplevel(self.win,bg=card,padx=18,pady=15)
        pop.title('Phillip II settings')
        pop.transient(self.win)
        pop.grab_set()
        fields={}
        for key,name,auto in zip(['exe','iso','home','code'],['Dolphin executable','Melee ISO','Dolphin User folder','Local connect code'],[*config(),'']):
            text(pop,name+'  ·  leave blank for automatic detection').pack(anchor='w',pady=(8,4))
            row=tk.Frame(pop,bg=card)
            row.pack(fill='x')
            v=fields[key]=tk.StringVar(value=prefs.get(key,''))
            tk.Entry(row,textvariable=v,width=65,font=('Segoe UI',10)).pack(side='left')
            if key!='code':
                def browse(var=v,folder=key=='home'):
                    value=(filedialog.askdirectory if folder else filedialog.askopenfilename)(parent=pop)
                    if value: var.set(value)
                button(row,'Browse',browse).pack(side='right')
                text(pop,auto).pack(anchor='w')
        text(pop,'Port 1').pack(anchor='w')
        fields['device']=tk.StringVar(value=prefs.get('device','Auto'))
        ttk.Combobox(pop,state='readonly',values=['Auto','Adapter','Standard'],textvariable=fields['device']).pack(anchor='w')
        def apply():
            prefs.update({k:v.get().strip() for k,v in fields.items()})
            self.save()
            self.show_code()
            pop.destroy()
        button(pop,'Save',apply,True).pack(anchor='e',pady=10)

    def refresh(self,event=None):
        def select(key,values):
            self.boxes[key]['values']=values
            if self.vars[key].get() not in values: self.vars[key].set(values[0])
            return self.vars[key].get()
        fighters={label(c):c for m in catalog for c in m['characters']}
        self.ai=fighters[select('ai',sorted(fighters))]
        entries=[m for m in catalog if self.ai in m['characters']]
        against=select('matchup',['Any']+sorted({label(c) for m in entries for c in m['opponents']}))
        entries=[m for m in entries if against=='Any' or against in map(label,m['opponents'])]
        delay=select('delay',['All']+sorted({str(m['delay']) for m in entries}))
        self.table.delete(*self.table.get_children())
        self.visible={}
        def rating(m): return m.get('ratings',{}).get(self.ai,9999)
        for m in sorted(entries,key=rating):
            if delay!='All' and str(m['delay'])!=delay: continue
            file=DATA/'Models'/m['sha256'][:16]/m['url'].split('/')[-1]
            local=file.is_file() and file.stat().st_size==m['size']
            name=m['name']
            self.visible[name]=(m,local)
            size=('Cached ' if local else '↓ ')+f"{m['size']/1e6:.1f} MB"
            self.table.insert('', 'end',iid=name,values=(name,size,str(m['delay'])+' fr',rating(m) if rating(m)!=9999 else '—'))
        key=prefs.get('model','diamond')
        if key not in self.visible: key=next(iter(self.visible))
        self.table.selection_set(key)
        self.table.see(key)
        self.choose()

    def choose(self,event=None):
        if not self.table.selection(): return
        key=self.table.selection()[0]
        m,local=self.visible[key]
        self.summary.config(text=('Cached' if local else 'Download on Play')+f"  ·  {m['size']/1e6:.1f} MB  ·  "+key)
        prefs['model']=key
        self.save()

    def logs(self):
        path=DATA/'Launch.log'
        if path.exists(): os.startfile(path)
        else: messagebox.showinfo('Launch log','Press Play to create a session log.')

    def toggle(self):
        if self.process:
            if self.stopped: return
            self.stopped=True
            self.stopfile.touch()
            self.status.config(text='Stopping…')
            self.win.after(5500,lambda p=self.process:self.force(p))
            return
        paths=[prefs.get(k) or default for k,default in zip(('exe','iso','home'),config())]
        if not prefs.get('home') and prefs.get('exe'): paths[2]=str(Path(paths[0]).parent/'User')
        if not all(Path(p).exists() and p for p in paths):
            messagebox.showerror('Game files','Choose Dolphin, ISO and the User folder in Settings.')
            return
        self.stopfile=DATA/(uuid.uuid4().hex+'.stop')
        env=dict(os.environ,PHILLIP_STOP=str(self.stopfile),PHILLIP_CACHE=str(DATA/'Models'))
        self.offset=0
        self.stopped=False
        self.bar['value']=0
        self.status.config(text='Starting engine…')
        self.log=DATA/'Launch.log'
        cmd=[str(ROOT/'python.exe'),'-IBu','-X','utf8',str(ROOT/'play.py'),*paths,prefs['model'],self.ai,prefs.get('device','Auto')]
        with self.log.open('wb') as stream:
            self.process=subprocess.Popen(cmd,env=env,stdout=stream,stderr=stream,creationflags=subprocess.CREATE_NO_WINDOW)
        self.play.config(text='■   STOP')
        self.settings.config(state='disabled')
        for box in self.boxes.values(): box.configure(state='disabled')
        self.table.configure(selectmode='none')
        self.poll()

    def force(self,p):
        if p.poll() is None:
            subprocess.run([str(Path(os.environ['SystemRoot'])/'System32/taskkill.exe'),'/T','/F','/PID',str(p.pid)],creationflags=subprocess.CREATE_NO_WINDOW)

    def poll(self):
        rc=self.process.poll()
        with self.log.open('rb') as stream:
            stream.seek(self.offset)
            for raw in stream:
                if not raw.endswith(b'\n'): break
                self.offset+=len(raw)
                line=raw.decode('utf-8','replace').strip()
                if self.stopped: continue
                if line.startswith('@@bytes '):
                    done,total=map(int,line.split()[1:])
                    self.bar['value']=100*done/total
                    self.status.config(text=f'Downloading  {done*100//total}%   ·   {done/1e6:.1f} of {total/1e6:.1f} MB')
                elif line.startswith('@@ '): self.status.config(text=line[3:][:70])
        if rc is None:
            self.win.after(200,self.poll)
            return
        self.process=None
        self.stopfile.unlink(missing_ok=True)
        if self.closing: self.win.destroy(); return
        self.status.config(text='Stopped' if self.stopped else ('Check Launch log for details' if rc else 'Match ended'))
        self.play.config(text='▶   PLAY')
        self.settings.config(state='normal')
        self.table.configure(selectmode='browse')
        self.bar['value']=0
        for box in self.boxes.values(): box.configure(state='readonly')
        self.refresh()

    def close(self):
        if self.process:
            self.closing=True
            self.toggle()
        else: self.win.destroy()

if __name__=='__main__':
    win=tk.Tk()
    smoke='--smoke' in sys.argv
    if smoke: win.withdraw()
    ui=App(win)
    if smoke:
        win.update()
        assert ui.table.selection() and ui.visible
        ui.vars['ai'].set('Marth')
        ui.refresh()
        assert ui.ai=='MARTH'
        from slippi_ai import models,session
        import onnxruntime,certifi,melee,win32file,pywintypes
        assert Path(melee.__file__).resolve().is_relative_to(ROOT)
        assert (ROOT/"Lib/site-packages/melee/GALE01r2.ini").is_file()
        assert models.ModelInfo.from_json(catalog[0]).compatible()
        print('GUI, catalog, model selection and ONNX engine passed',onnxruntime.__version__)
        win.destroy()
    else: win.mainloop()
