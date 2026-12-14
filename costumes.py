"""Local P2 costume feedback for NTSC 1.02, libmelee 0.49.0."""
import json
import logging
from pathlib import Path

COLORS=json.loads(Path(__file__).with_name('costumes.json').read_text(encoding='utf-8'))

def add_local_feedback(ini):
    # libmelee already reports door 1's costume at 0x3F. Reuse the next
    # online-only name-entry byte for door 2 in this local-only session.
    # CSSDoor.costume is at +0x0D, door stride 0x24 (mn/types.h).
    original='9883003F 3C80804D\n60846CF6 88840000\n98830040'
    local='9883003F 3C80803F\n60840E2D 88840000\n98830040'
    text=ini.read_text()
    if text.count(original)!=1:
        raise RuntimeError("Unexpected libmelee menu format. Cannot read the AI costume.")
    ini.write_text(text.replace(original,local))

def install_reader(melee):
    # Only touch libmelee's generated INI inside its disposable -u directory.
    setup=melee.Console._setup_gecko_codes
    def setup_local(console):
        setup(console)
        home=Path(console._get_dolphin_home_path())
        if not console.temp_dir or home.resolve()!=(Path(console.temp_dir)/'User').resolve():
            raise RuntimeError('Expected an isolated Dolphin profile.')
        add_local_feedback(home/'GameSettings'/'GALE01r2.ini')
    melee.Console._setup_gecko_codes=setup_local

    decode=melee.Console._Console__handle_slippstream_menu_event
    def decode_local(console,event,gs):
        result=decode(console,event,gs)
        if gs.menu_state==melee.Menu.CHARACTER_SELECT:
            for port in (1,2):
                gs.players[port].costume=int(event[0x3E+port])
        return result
    melee.Console._Console__handle_slippstream_menu_event=decode_local

class ColorPicker:
    def __init__(self,melee,fighter,index,status):
        self.melee=melee
        self.colors=COLORS.get(fighter,[])
        self.index=index
        if not 0<=index<len(self.colors):
            raise ValueError('Invalid AI costume for '+fighter)
        self.target=melee.Character['ZELDA' if fighter=='SHEIK' else fighter]
        self.status=status
        self.reset()

    def reset(self):
        self.wait=0
        self.attempts=0
        self.notice=None

    def announce(self,message):
        if self.notice!=message:
            self.notice=message
            self.status(message)
            logging.info(message)

    def step(self,gs,pad):
        m=self.melee
        if pad.port!=2 or gs.menu_state!=m.Menu.CHARACTER_SELECT or gs.submenu==m.SubMenu.NAME_ENTRY_SUBMENU:
            self.reset()
            return
        ai=gs.players.get(2)
        if not ai or not ai.coin_down or ai.character!=self.target:
            self.reset()
            return
        current=ai.costume
        human=gs.players.get(1)
        name=self.colors[self.index]['name']
        if current==self.index:
            self.attempts=0
            self.wait=0
            self.announce(f'P2 · {name} ready. Choose your fighter on port 1 and press Start.')
            return
        if (human and human.character==self.target and human.costume==self.index
                and human.controller_status!=m.ControllerStatus.CONTROLLER_UNPLUGGED):
            self.wait=self.attempts=0
            self.announce(f'Port 1 has {name}. Phillip will use another color while it is taken.')
            return
        if self.wait:
            self.wait-=1
            return
        if current>=len(self.colors) or self.attempts>=2*len(self.colors):
            self.announce('Could not confirm the requested P2 color. Check character select.')
            return
        # The upstream menu helper neutralizes the pad after the coin lands.
        # Tap once, then wait for feedback before sending any further input.
        steps=(self.index-current)%len(self.colors)
        pad.press_button(m.Button.BUTTON_X if steps<=len(self.colors)/2 else m.Button.BUTTON_Y)
        self.wait=5
        self.attempts+=1
