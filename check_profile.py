"""Offline profile regression test. Does not launch Dolphin or start a match."""
from pathlib import Path
from types import SimpleNamespace
import configparser, tempfile, runpy, shutil
from melee.console import Console, _copytree_safe
bridge = runpy.run_path(str(Path(__file__).with_name('play.py')))
def check(home):
    with tempfile.TemporaryDirectory() as d:
        source = Path(d)/'profile'
        user = Path(d)/'User'
        (source/'Config').mkdir(parents=True)
        bridge['copy_display_settings'](home/'Config',source/'Config')
        bridge['copy_melee_codes'](home,source)
        _copytree_safe(source,user)
        obj=SimpleNamespace(_get_dolphin_home_path=lambda:str(user),
            _get_dolphin_config_path=lambda:str(user/'Config'),infinite_time=False,
            instant_match_restart=False,use_exi_inputs=False,enable_ffw=False,
            is_mainline=True,online_delay=bridge['LOCAL_DELAY'],slippi_port=12345,
            blocking_input=True,save_replays=False,replay_dir=None,replay_monthly_folders=None,
            gfx_backend=None,fullscreen=None,background_input=True,disable_audio=False,
            audio_backend='',overclock=None,emulation_speed=1,dump_config=None,log_level=3,log_types=[])
        Console._setup_dolphin_ini(obj)
        Console._setup_gecko_codes(obj)
        config=configparser.ConfigParser()
        config.read(user/'Config/Dolphin.ini')
        assert config.getint('Slippi','OnlineDelay')==2
        saved=configparser.ConfigParser()
        saved.read(home/'Config/Dolphin.ini')
        assert saved.get('Display','Fullscreen',fallback=None)==config.get('Display','Fullscreen',fallback=None)
        if (home/'Config/Qt.ini').exists():
            assert (home/'Config/Qt.ini').read_bytes()==(user/'Config/Qt.ini').read_bytes()
        game=user/'GameSettings'
        assert bridge['BOT_CODE'] in (game/'GALE01r2.ini').read_text()
        result=(game/'GALE01.ini').read_text()
        assert bridge['DELAY_CODE'] in result.split('[Gecko_Disabled]')[0]
        return result

if __name__=='__main__':
    with tempfile.TemporaryDirectory() as temp:
        home=Path(temp)
        (home/'Config').mkdir()
        for name in ['Dolphin.ini','GFX.ini']:
            (home/'Config'/name).touch()
        (home/'Config/Dolphin.ini').write_text('[Display]\nFullscreen = True\n')
        (home/'Config/Qt.ini').write_bytes(b'[renderwidget]\ngeometry=@ByteArray(\\x1\\xd9)\n')
        (home/'GameSettings').mkdir()
        (home/'GameSettings/GALE01.ini').write_text(
            '[Gecko]\n$Example [Author]\n*example\n$Unused\n*unused\n'
            '[Gecko_Enabled]\n$Example\n$Optional: Widescreen 16:9\n'
            '[Gecko_Disabled]\n$Recommended: Lagless FoD\n'+bridge['BOT_CODE']+'\n')
        result=check(home)
        assert '$Example [Author]' in result and '$Unused' not in result
        assert '$Optional: Widescreen 16:9' in result
        assert '[Gecko_Disabled]\n$Recommended: Lagless FoD' in result
        assert bridge['BOT_CODE'] not in result
        print('Temporary profile checks passed')
