"""Portable Windows frontend. The engine runs in its own child process."""
import json, os, sys, subprocess, uuid, traceback, queue, runpy, threading, time
from pathlib import Path
import re, webbrowser
from send2trash import send2trash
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
registry=runpy.run_path(str(ROOT/'catalog.py'))
cache=DATA/'catalog-v1.json'
snapshot=registry['load'](cache)
catalog=snapshot['models']
prefs=read(DATA/'settings.json')
ranks=dict(zip(('bronze','silver','gold','plat','diamond','master','gm','super-gm'),
              ('Bronze','Silver','Gold','Platinum','Diamond','Master','Grandmaster','Super Grandmaster')))
colors=read(ROOT/'costumes.json')
version=(ROOT/'version.txt').read_text().strip()
models_dir=DATA/'Models'
def model_file(m):
    return models_dir/m['sha256'][:16]/m['url'].split('/')[-1]

def scan():
    files={}
    models_dir.mkdir(exist_ok=True)
    if models_dir.is_symlink() or models_dir.is_junction(): return files
    for folder in models_dir.iterdir():
        if not re.fullmatch('[a-f0-9]{16}',folder.name) or folder.is_symlink() or folder.is_junction() or not folder.is_dir(): continue
        for file in folder.iterdir():
            if not file.name.endswith(('.onnx','.onnx.part')) or file.is_symlink() or not file.is_file(): continue
            try: st=file.stat()
            except FileNotFoundError: continue
            files[file]=(st.st_size,st.st_mtime_ns,st.st_ino)
    return files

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
        win.title('Phillip Launcher')
        win.iconbitmap(str(ROOT/'art/Phillip.ico'))
        win.geometry('1100x660')
        win.minsize(1040,630)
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
        self.icons={key:tk.PhotoImage(file=str(ROOT/'art'/(key+'.png'))) for key in ['fox',*list(ranks)[:-1]]}
        self.icons['super-gm']=self.icons['gm-v1']=self.icons['gm']
        self.logo=tk.Button(head,image=self.icons['fox'],bg=head['bg'],activebackground=head['bg'],relief='flat',cursor='hand2',command=self.updates)
        self.logo.pack(side='left')
        self.jobs=[]
        self.cache_request=False
        self.ranked=tk.BooleanVar(value=prefs.get('ranked',False))
        self.play=button(head,'▶   PLAY',self.toggle,True)
        self.play.pack(side='left',padx=24)
        self.settings=button(head,'Settings',self.edit)
        self.settings.pack(side='right')
        self.filter=tk.Checkbutton(head,text="Ranked Models Only",variable=self.ranked,command=self.filter_changed,
            bg=head['bg'],fg="white",selectcolor=card,activebackground=head['bg'],activeforeground="white")
        self.filter.pack(side='right',padx=20)
        footer=tk.Frame(win,bg=bg,padx=20,pady=12)
        footer.pack(side='bottom',fill='x')
        self.status=text(footer,'Ready for local play')
        self.status.pack(side='left')
        self.download=button(footer,'Download',self.download_selected)
        self.download.pack(side='right')
        self.bar=ttk.Progressbar(footer,length=195,maximum=100)
        self.bar.pack(side='right',padx=14)
        body=tk.Frame(win,bg=bg,padx=20,pady=12)
        body.pack(fill='both',expand=True)
        left=tk.Frame(body,bg=card,padx=20,pady=16)
        left.pack(side='left',fill='y',padx=(0,14))
        self.portrait=text(left,'')
        self.portrait.pack()
        self.vars={}
        self.boxes={}
        for key,title,default in [('ai','AI character','Fox'),('color','AI color',''),('matchup','Trained against','Any'),('delay','Reaction delay','All')]:
            text(left,title).pack(anchor='w',pady=(7,2))
            v=self.vars[key]=tk.StringVar(value=prefs.get(key,default))
            box=self.boxes[key]=ttk.Combobox(left,textvariable=v,state='readonly',font=('Segoe UI',11),width=22)
            box.pack(fill='x')
            box.bind('<<ComboboxSelected>>',self.refresh)
        text(left,'Port 1  ·  You\nPort 2  ·  Phillip\nSlippi input delay  ·  2 frames').pack(anchor='w',pady=10)
        right=tk.Frame(body,bg=card,padx=14,pady=12)
        right.pack(side='left',fill='both',expand=True)
        line=tk.Frame(right,bg=card)
        line.pack(fill='x',pady=(0,8))
        text(line,'Skill level',True).pack(side='left')
        self.check_button=button(line,'Refresh',self.check)
        self.check_button.pack(side='right')
        self.checked=text(line,'')
        self.checked.pack(side='right',padx=10)
        self.checking=False
        self.last=snapshot.get('checked')
        self.result=queue.Queue()
        self.note='Saved list' if self.last else 'Bundled list'
        self.omitted=snapshot.get('omitted',0)
        self.summary=text(right,'')
        self.summary.pack(side='bottom',anchor='w',pady=8)
        self.sort=prefs.get('sort','Updated')
        self.desc=prefs.get('desc',True)
        self.columns=('Model','Updated','Size','Cached','Delay','Rating')
        self.table=ttk.Treeview(right,columns=self.columns,show='tree headings',selectmode='browse')
        self.table.column('#0',width=36,stretch=False)
        for name,width in zip(self.columns,(208,110,88,76,69,75)):
            self.table.heading(name,text=name,command=lambda key=name:self.sort_by(key))
            self.table.column(name,width=width,anchor='w' if name=='Model' else 'center')
        scroll=ttk.Scrollbar(right,command=self.table.yview)
        scroll.pack(side='right',fill='y')
        self.table.configure(yscrollcommand=scroll.set)
        self.table.pack(fill='both',expand=True)
        self.table.bind('<<TreeviewSelect>>',self.choose)
        self.refresh()
        self.watch()

    def watch(self):
        if not self.process:
            current=scan()
            if getattr(self,'files',current)!=current: self.refresh()
            self.files=current
        self.win.after(4000,self.watch)

    def filter_changed(self):
        prefs['ranked']=self.ranked.get()
        self.sort,self.desc=('Rank',False) if self.ranked.get() else ('Updated',True)
        prefs.update(sort=self.sort,desc=self.desc)
        self.refresh(from_top=True)

    def badge(self):
        stamp=time.strftime('%b %d %H:%M',time.localtime(self.last)) if self.last else ''
        extra=f" · {self.omitted} incompatible" if self.omitted else ''
        message='Checking…' if self.checking else self.note
        self.checked.config(text=f"{len(self.visible)} of {len(catalog)} · {message} {stamp}"+extra)

    def check(self):
        if self.checking or self.process: return
        self.checking=True
        self.check_button.config(state='disabled')
        self.badge()
        def worker():
            try: self.result.put(registry['refresh'](cache))
            except Exception:
                traceback.print_exc()
                self.result.put(None)
        threading.Thread(target=worker,daemon=True).start()
        self.win.after(150,self.finish_check)

    def finish_check(self):
        if self.process or self.result.empty():
            self.win.after(300,self.finish_check)
            return
        data=self.result.get_nowait()
        self.checking=False
        self.check_button.config(state='normal')
        requested=self.cache_request
        self.cache_request=False
        if data is None:
            if requested: messagebox.showerror('Cache','Unable to check for updates. Please try again.')
            self.note='Last checked' if self.last else 'Check failed · bundled'
            if self.last: self.note='Check failed · last'
            self.badge()
            return
        old={m['sha256'] for m in catalog}
        count=sum(m['sha256'] not in old for m in data['models'])
        self.note=f'{count} new · checked' if count else 'Checked'
        self.last=data['checked']
        self.omitted=data.get('omitted',0)
        if data['models']!=catalog:
            catalog[:]=data['models']
            self.refresh(from_top=True)
        self.badge()
        if requested: self.offer_updates()

    def periodic(self):
        self.check()
        self.win.after(3600000,self.periodic)

    def save(self):
        prefs.update({k:v.get() for k,v in self.vars.items()})
        (DATA/'settings.json').write_text(json.dumps(prefs),encoding='utf-8')

    def edit(self):
        pop=tk.Toplevel(self.win,bg=card,padx=18,pady=15)
        pop.title('Phillip Launcher settings')
        pop.transient(self.win)
        pop.grab_set()
        fields={}
        for key,name,auto in zip(['exe','iso','home'],['Dolphin executable','Melee ISO','Dolphin User folder'],config()):
            text(pop,name+'  ·  leave blank for automatic detection').pack(anchor='w',pady=(8,4))
            row=tk.Frame(pop,bg=card)
            row.pack(fill='x')
            v=fields[key]=tk.StringVar(value=prefs.get(key,''))
            tk.Entry(row,textvariable=v,width=65,font=('Segoe UI',10)).pack(side='left')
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
            pop.destroy()
        actions=tk.Frame(pop,bg=card)
        actions.pack(fill='x',pady=10)
        button(actions,'Data Management',lambda:self.manage(pop)).pack(side='left')
        button(actions,'Launch log',self.logs).pack(side='left',padx=8)
        button(actions,'Save',apply,True).pack(side='right')

    def sort_by(self,key):
        if self.process: return
        if self.ranked.get() and key=='Model': key='Rank'
        self.desc=not self.desc if self.sort==key else key in ('Updated','Rating','Cached')
        self.sort=key
        prefs.update(sort=key,desc=self.desc)
        self.refresh(from_top=True)

    def refresh(self,event=None,from_top=False):
        def select(key,values):
            self.boxes[key]['values']=values
            if self.vars[key].get() not in values: self.vars[key].set(values[0])
            return self.vars[key].get()
        fighters={label(c):c for m in catalog for c in m['characters']}
        self.ai=fighters[select('ai',sorted(fighters))]
        options=[x['name'] for x in colors.get(self.ai,[])] or ['Default']
        if getattr(self,'last_ai',None)!=self.ai:
            self.vars['color'].set(prefs.get('palette',{}).get(self.ai,options[0]))
            self.last_ai=self.ai
        choice=select('color',options)
        self.costume=options.index(choice)
        prefs.setdefault('palette',{})[self.ai]=choice
        picture=ROOT/'art'/f'{self.ai}-{self.costume+1}.png'
        self.photo=tk.PhotoImage(file=str(picture)) if picture.exists() else self.icons['fox']
        self.portrait.config(image=self.photo)
        entries=[m for m in catalog if self.ai in m['characters'] and (not self.ranked.get() or m['name'] in ranks)]
        against=select('matchup',['Any']+sorted({label(c) for m in entries for c in m['opponents']}))
        entries=[m for m in entries if against=='Any' or against in map(label,m['opponents'])]
        delay=select('delay',['All']+sorted({str(m['delay']) for m in entries}))
        self.table.delete(*self.table.get_children())
        self.visible={}
        def rating(m): return m.get('ratings',{}).get(self.ai,9999)
        for m in entries:
            if delay!='All' and str(m['delay'])!=delay: continue
            file=model_file(m)
            local=file.is_file() and file.stat().st_size==m['size']
            name=m['name']
            self.visible[name]=(m,local)
        def sort_key(pair):
            m,local=pair
            return {'Rank':list(ranks).index(m['name']) if m['name'] in ranks else 99,'Model':m['name'].casefold(),'Size':m['size'],'Updated':m.get('file_updated',''),
                    'Cached':local,'Delay':m['delay'],'Rating':rating(m)}[self.sort]
        pairs=sorted(self.visible.values(),key=lambda pair:pair[0]['name'].casefold())
        pairs.sort(key=sort_key,reverse=self.desc)
        if self.sort=='Rating': pairs.sort(key=lambda pair:rating(pair[0])==9999)
        if self.sort=='Updated': pairs.sort(key=lambda pair:not pair[0].get('file_updated'))
        for column in self.columns:
            title='Rank' if column=='Model' and self.ranked.get() else column
            self.table.heading(column,text=title+((' ▼' if self.desc else ' ▲') if title==self.sort else ''))
        for m,local in pairs:
            self.table.insert('', 'end',iid=m['name'],image=self.icons.get(m['name'],''),values=(ranks.get(m['name'],m['name']),m.get('file_updated','')[:10] or '—',
                f"{m['size']/1e6:.1f} MB",'Yes' if local else '↓',str(m['delay'])+' fr',rating(m) if rating(m)!=9999 else '—'))
        if not self.visible:
            self.play.config(state='disabled')
            self.download.config(state='disabled')
            self.summary.config(text='No ranked models for this fighter. Turn off Ranked Models Only.')
            self.save()
            self.badge()
            return
        self.play.config(state='normal')
        key=prefs.get('model','diamond')
        if key not in self.visible: key=next(iter(self.visible))
        self.table.selection_set(key)
        if from_top: self.table.yview_moveto(0)
        else: self.table.see(key)
        self.choose()
        self.badge()

    def choose(self,event=None):
        if not self.table.selection(): return
        key=self.table.selection()[0]
        m,local=self.visible[key]
        self.download.config(state='disabled' if self.process or local else 'normal')
        self.summary.config(text=('Cached' if local else 'Download on Play')+f"  ·  {m['size']/1e6:.1f} MB  ·  "+key)
        prefs['model']=key
        self.save()

    def updates(self):
        self.logo.config(state='disabled')
        result=queue.Queue()
        def worker():
            try:
                releases,_=registry['get']('https://api.github.com/repos/towenaarspace/phillip-launcher/releases?per_page=100')
                matches=[r['tag_name'] for r in releases if not r['draft'] and not r['prerelease']
                         and re.fullmatch(r'v[0-9]+\.[0-9]+\.[0-9]+',r['tag_name'])
                         and any(a['name'].endswith('-Windows-x64.zip') and a['state']=='uploaded' for a in r['assets'])]
                result.put(max(matches,key=lambda tag:tuple(map(int,tag[1:].split('.')))))
            except Exception:
                result.put(None)
        def finish():
            if result.empty():
                self.win.after(200,finish)
                return
            self.logo.config(state='normal')
            tag=result.get()
            if not tag: messagebox.showerror('Updates','Unable to check GitHub. Please try again later.')
            elif tuple(map(int,tag[1:].split('.'))) > tuple(map(int,version.split('.'))):
                if messagebox.askyesno('Updates',f'{tag} is available. Open the release on GitHub?'):
                    webbrowser.open('https://github.com/towenaarspace/phillip-launcher/releases/tag/'+tag)
            else: messagebox.showinfo('Updates',f'Phillip Launcher {version} is up to date.')
        threading.Thread(target=worker,daemon=True).start()
        finish()

    def download_selected(self):
        if self.process or not self.table.selection(): return
        m=self.visible[self.table.selection()[0]][0]
        self.start_job(['--download',m['name'],self.ai,m['sha256']])

    def offer_updates(self):
        files=scan()
        names=set()
        for f in files:
            info=read(f.parent/'info.json')
            if str(info.get('sha256','')).startswith(f.parent.name):
                names.add(info.get('name'))
        jobs=[]
        size=0
        for m in catalog:
            file=model_file(m)
            if (m['name'] in names or file in files or file.with_suffix('.onnx.part') in files) and files.get(file,(-1,))[0]!=m['size']:
                jobs.append(['--download',m['name'],m['characters'][0],m['sha256']])
                size+=m['size']
        if not jobs:
            messagebox.showinfo('Cache','No cache updates needed.')
        elif messagebox.askyesno('Update Cache',f'Download {len(jobs)} model(s) ({size/1e6:.1f} MB)? Previous versions will be kept.'):
            self.jobs=jobs[1:]
            self.start_job(jobs[0])

    def manage(self,parent):
        pop=tk.Toplevel(parent,bg=card,padx=16,pady=16)
        pop.title('Data Management')
        pop.transient(parent)
        pop.grab_set()
        title=text(pop,'',True)
        title.pack(anchor='w')
        box=tk.Listbox(pop,bg=bg,fg='white',width=88,height=14,font=('Segoe UI',10),exportselection=False)
        box.pack(fill='both',expand=True,pady=10)
        files={}
        def reload():
            nonlocal files
            files=scan()
            box.delete(0,'end')
            for f,st in files.items(): box.insert('end',f'{f.name}   ·   {st[0]/1e6:.1f} MB   ·   {f.parent.name}')
            title.config(text=f'{len(files)} files   ·   {sum(v[0] for v in files.values())/1e6:.1f} MB')
        def remove(all_files=False):
            items=list(files) if all_files else [list(files)[i] for i in box.curselection()]
            if not items or self.process: return
            if not messagebox.askyesno('Clear Cache',f'Move {len(items)} model file(s) to the Recycle Bin?',parent=pop): return
            try:
                for f in items:
                    if scan().get(f)==files[f]: send2trash(str(f))
            except OSError as error: messagebox.showerror('Cache',str(error),parent=pop)
            reload()
            self.refresh()
        def update():
            if self.checking or self.process:
                messagebox.showinfo('Cache','Please wait for the current operation to finish.',parent=pop)
                return
            parent.destroy()
            self.cache_request=True
            self.check()
        actions=tk.Frame(pop,bg=card)
        actions.pack(fill='x')
        for name,cmd in [('Update Cache',update),('Clear Cache',lambda:remove(True)),('Open Models Folder',lambda:os.startfile(models_dir)),('Remove selected',remove),('Rescan',reload)]:
            button(actions,name,cmd).pack(side='left',padx=2)
        reload()
        pop.protocol('WM_DELETE_WINDOW',lambda:(pop.destroy(),parent.grab_set()))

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
        m=self.visible[prefs['model']][0]
        self.start_job([*paths,m['name'],self.ai,prefs.get('device','Auto'),m['sha256'],str(self.costume)])

    def start_job(self,args):
        self.downloading=args[0]=='--download'
        self.stopfile=DATA/(uuid.uuid4().hex+'.stop')
        env=dict(os.environ,PHILLIP_STOP=str(self.stopfile),PHILLIP_CACHE=str(DATA/'Models'))
        self.offset=0
        self.stopped=False
        self.bar['value']=0
        self.status.config(text='Starting engine…')
        self.log=DATA/'Launch.log'
        cmd=[str(ROOT/'python.exe'),'-IBu','-X','utf8',str(ROOT/'play.py'),*args]
        self.filter.config(state='disabled')
        self.download.config(state='disabled')
        with self.log.open('wb') as stream:
            self.process=subprocess.Popen(cmd,env=env,stdout=stream,stderr=stream,creationflags=subprocess.CREATE_NO_WINDOW)
        self.play.config(text='■   STOP',state='normal')
        self.settings.config(state='disabled')
        self.check_button.config(state='disabled')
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
        if not rc and not self.stopped and self.jobs:
            self.start_job(self.jobs.pop(0))
            return
        self.jobs.clear()
        self.filter.config(state='normal')
        self.status.config(text='Stopped' if self.stopped else ('Check Settings → Launch log' if rc else ('Download complete' if self.downloading else 'Match ended')))
        self.play.config(text='▶   PLAY')
        self.settings.config(state='normal')
        if not self.checking: self.check_button.config(state='normal')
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
        ui.result.put(dict(snapshot,checked=int(time.time())))
        ui.finish_check()
        assert 'Checked' in ui.checked['text']
        ui.result.put(None)
        ui.finish_check()
        assert 'failed' in ui.checked['text']
        before=ui.table.selection()
        for column in ui.columns:
            for _ in range(2):
                ui.sort_by(column)
                assert before==ui.table.selection()
                if column=='Updated':
                    dates=[ui.table.set(k,'Updated') for k in ui.table.get_children()]
                    assert dates==sorted(dates,reverse=ui.desc)
        ui.vars['ai'].set('Marth')
        ui.refresh()
        assert ui.ai=='MARTH'
        ui.ranked.set(True)
        ui.filter_changed()
        assert list(ui.table.get_children())[-2:]==['gm','super-gm']
        ui.vars['color'].set(colors['MARTH'][1]['name'])
        ui.refresh()
        assert ui.costume==1 and ui.photo is not ui.icons['fox']
        ui.edit()
        win.update()
        ui.manage(next(child for child in win.winfo_children() if isinstance(child,tk.Toplevel)))
        win.update()
        assert not scan()
        from slippi_ai import models,session
        import onnxruntime,certifi,melee,win32file,pywintypes
        assert Path(melee.__file__).resolve().is_relative_to(ROOT)
        assert (ROOT/"Lib/site-packages/melee/GALE01r2.ini").is_file()
        assert models.ModelInfo.from_json(catalog[0]).compatible()
        print('GUI, catalog, model selection and ONNX engine passed',onnxruntime.__version__)
        win.destroy()
    else:
        ui.periodic()
        win.mainloop()
