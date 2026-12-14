"""Exercise the pinned menu decoder and controller helper without launching a game."""
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock
import json, runpy, tempfile
import melee

root=Path(__file__).parent
lib=runpy.run_path(str(root/'costumes.py'))
colors=lib['COLORS']
lib['install_reader'](melee)
with tempfile.TemporaryDirectory() as tmp:
    user=Path(tmp)/'User'
    setup=SimpleNamespace(temp_dir=tmp,_get_dolphin_home_path=lambda:str(user),
        infinite_time=False,instant_match_restart=False,use_exi_inputs=False,enable_ffw=False)
    melee.Console._setup_gecko_codes(setup)
    contents=(user/'GameSettings/GALE01r2.ini').read_text()
    assert '60840E2D 88840000' in contents and '$Optional: Extract Menu Info' in contents

def state(character, current, taken):
    raw=bytearray(0x49)
    raw[2]=2
    icon=melee.enums.from_internal(character)
    raw[0x29]=icon if taken is not None else 255
    raw[0x2A]=icon
    raw[0x2E]=2
    raw[0x3F]=taken or 0
    raw[0x40]=current
    gs=melee.GameState()
    melee.Console._Console__handle_slippstream_menu_event(None,raw,gs)
    assert gs.players[2].costume==current and gs.players[2].character==character
    return gs

def simulate(fighter,goal,start,taken):
    picker=lib['ColorPicker'](melee,fighter,goal,lambda _:None)
    pad=Mock(port=2)
    pad.prev.button={melee.Button.BUTTON_B:False}
    helper=melee.MenuHelper()
    current=start
    for frame in range(44):
        gs=state(picker.target,current,taken)
        gs.frame=frame
        pad.press_button.reset_mock()
        helper.menu_helper_simple(gs,pad,character_selected=melee.Character[fighter],
                                  stage_selected=melee.Stage.RANDOM_STAGE,autostart=False)
        picker.step(gs,pad)
        if pad.press_button.called:
            assert taken!=goal and current!=goal
            button=pad.press_button.call_args.args[0]
            step={melee.Button.BUTTON_X:1,melee.Button.BUTTON_Y:-1}[button]
            current=(current+step)%len(colors[fighter])
            if current==taken: current=(current+step)%len(colors[fighter])
        elif current==goal or taken==goal:
            return
    raise AssertionError((fighter,goal,start,taken))

roster=set(c for m in json.loads((root/'index.json').read_text())['models'] for c in m['characters'])
assert roster<=colors.keys()
count=0
for fighter in roster:
    for goal in range(len(colors[fighter])):
        for start in range(len(colors[fighter])):
            simulate(fighter,goal,start,None)
            count+=1
        simulate(fighter,goal,(goal+1)%len(colors[fighter]),goal)
        simulate(fighter,goal,(goal+2)%len(colors[fighter]),(goal+1)%len(colors[fighter]))
        count+=2
print(len(roster),'fighters,',sum(len(colors[f]) for f in roster),'costumes,',count,'local menu simulations passed')
