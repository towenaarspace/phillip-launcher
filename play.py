"""Local-only bridge to the same Session used by scripts/eval_two.py."""
import configparser, runpy, logging, os, shutil, signal, sys, tempfile, threading, traceback
from pathlib import Path

def status(message):
    print("@@ " + message, flush=True)

LOCAL_DELAY = 2
DELAY_CODE = '$Recommended: Apply Delay to all In-Game Scenes'
BOT_CODE = '$Optional: Extract Menu Info'

def copy_melee_codes(home, destination):
    """Carry over the player's Gecko selections, keeping libmelee's revision file separate."""
    choices = {}
    definitions = {}
    for name in ('GALE01.ini', 'GALE01r2.ini'):
        file = Path(home) / 'GameSettings' / name
        if not file.is_file():
            continue
        section = ''
        current = None
        for raw in file.read_text(encoding='utf-8-sig', errors='replace').splitlines():
            line = raw.strip()
            if line.startswith('['):
                section = line
                current = None
            elif section in ('[Gecko_Enabled]', '[Gecko_Disabled]') and line.startswith('$'):
                choices[line] = section == '[Gecko_Enabled]'
            elif section == '[Gecko]':
                if line.startswith('$'):
                    current = line.split(' [',1)[0].rstrip()
                    definitions[current] = []
                if current:
                    definitions[current].append(raw)
    # The bot needs menu extraction and Slippi's standard local input delay.
    choices.pop(BOT_CODE, None)
    choices[DELAY_CODE] = True
    lines = []
    for enabled in (True, False):
        codes = [key for key, flag in choices.items() if flag == enabled]
        if codes:
            lines.append('[Gecko_Enabled]' if enabled else '[Gecko_Disabled]')
            lines.extend(codes)
            logging.info("Melee overrides %s: %s", "on" if enabled else "off", ', '.join(codes))
    custom = [k for k in definitions if choices.get(k) and k != DELAY_CODE]
    if custom:
        lines.append('[Gecko]')
        for key in custom:
            lines.extend(definitions[key])
    folder = Path(destination) / 'GameSettings'
    folder.mkdir(exist_ok=True)
    (folder / 'GALE01.ini').write_text('\n'.join(lines)+'\n')


def copy_display_settings(source, cfg):
    # Qt serializes the saved screen and window rectangles as binary byte arrays.
    # Copy the file unchanged. Parsing and re-encoding it breaks Qt escapes.
    for name in ['Dolphin.ini','GCPadNew.ini','GFX.ini','GCKeyNew.ini','DSUClient.ini','Qt.ini']:
        if (source/name).is_file():
            shutil.copyfile(source/name, cfg/name)
    logging.info("Display: use Dolphin fullscreen preference, saved Qt layout %s",
                 "copied" if (cfg/'Qt.ini').is_file() else "not found")


def play():
    if os.name == "posix" and os.getpgrp() != os.getpid():
        os.setpgrp()
    stopped = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stopped.set())
    if os.name == "nt" and "PHILLIP_STOP" in os.environ:
        stop_file = Path(os.environ['PHILLIP_STOP'])
        def watch_stop():
            while not stopped.wait(0.2):
                if stop_file.exists():
                    stopped.set()
        threading.Thread(target=watch_stop, daemon=True).start()
    download_only = sys.argv[1:2] == ["--download"]
    unlocked = sys.argv[1:2] == ["--unlocked"]
    if download_only:
        model, fighter, digest = sys.argv[2:]
    else:
        if unlocked:
            app, iso, model, fighter, digest = sys.argv[2:]
            backend = runpy.run_path(str(Path(__file__).with_name("unlocked.py")))
            exe = backend["validate_game"](app)
        else:
            exe, iso, home, model, fighter, device, digest, *color_args = sys.argv[1:]
            if not os.access(exe, os.X_OK):
                raise ValueError("Select Slippi Dolphin.app in Settings.")
        if not iso or not Path(iso).is_file():
            raise ValueError("Melee ISO missing. Open Settings and choose the Melee ISO.")
        with open(iso, 'rb') as f:
            if f.read(8) != b'GALE01\x00\x02':
                raise ValueError("Choose an uncompressed Melee NTSC 1.02 ISO in Settings.")
        if not unlocked:
            logging.info("Selected Dolphin: %s", exe)
            logging.info("Profile source: %s", home)
            source = Path(home) / 'Config'
            if not (source / 'Dolphin.ini').is_file():
                raise ValueError("Choose the Dolphin User folder containing Config/Dolphin.ini.")
    status("Preparing download…" if download_only else "Loading the play engine…")
    import certifi
    os.environ['SSL_CERT_FILE'] = certifi.where()
    from slippi_ai import models
    registry = runpy.run_path(str(Path(__file__).with_name('catalog.py')))
    path = Path(os.environ['PHILLIP_CACHE']).parent/'catalog-v1.json'
    entry = registry['selected'](path,model,digest)
    info = models.ModelInfo.from_json(entry)
    if not info.compatible() or fighter not in info.characters:
        raise ValueError("This model cannot play the selected character.")
    cached = models.downloaded_path(info)
    if cached:
        status("Verifying cached model…")
        if models.sha256_file(cached) != info.sha256:
            Path(cached).unlink()
    def progress(done, size):
        print(f"@@bytes {done} {size}", flush=True)
    if not models.downloaded_path(info):
        progress(0, info.size)
    path = models.download(info, progress=progress, cancel=stopped)
    if stopped.is_set(): return
    if download_only:
        status("Model ready · " + model)
        return
    if unlocked:
        backend["play_unlocked"](exe, iso, path, fighter, info, stopped, status)
        return
    import melee
    from slippi_ai import session, utils
    status("Model ready · loading opponent…")
    logging.info("Verified %s · %s · %d frames", model, fighter, info.delay)
    def player():
        return utils.map_nt(lambda field: field.default, session.player_flags())
    human, ai = player(), player()
    human['type'] = 'human'
    ai.update(type='ai', character=melee.Character[fighter])
    ai['ai']['path'] = path
    picker = None
    if color_args:
        costumes = runpy.run_path(str(Path(__file__).with_name('costumes.py')))
        if fighter in costumes['COLORS']:
            index = int(color_args[0])
            picker = costumes['ColorPicker'](melee, fighter, index, status)
            costumes['install_reader'](melee)
            ai['costume'] = index
            logging.info('Requested P2 color: %s (%d)', picker.colors[index]['name'],index)
    with tempfile.TemporaryDirectory(prefix='Phillip-') as tmp:
        # Copy settings and the standard Melee save only. Never copy login data.
        cfg = Path(tmp) / 'Config'
        cfg.mkdir()
        copy_melee_codes(home, tmp)
        copy_display_settings(source, cfg)
        relative = Path('GC/USA/Card A/01-GALE-SuperSmashBros0110290334.gci')
        save = Path(home) / relative
        if save.is_file():
            target = Path(tmp) / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(save, target)
            logging.info("Copied Melee save to temporary profile")
        else:
            logging.warning("Melee save missing in this profile. Dolphin may prompt for a new save.")
        ini = configparser.RawConfigParser()
        ini.read(cfg/'Dolphin.ini')
        if not ini.has_section('Core'): ini.add_section('Core')
        if device != 'Auto':
            ini['Core']['SIDevice0'] = '12' if device=='Adapter' else '6'
        for i in [2,3]: ini['Core'][f'SIDevice{i}']='0'
        for key in ['MemcardAPath','MemcardBPath','GCIFolderAPath','GCIFolderBPath']:
            ini.remove_option('Core',key)
        with (cfg/'Dolphin.ini').open('w') as f: ini.write(f)
        dolphin = session.default_dolphin_config()
        dolphin.path, dolphin.iso = exe, iso
        dolphin.copy_home_directory = dolphin.tmp_home_directory = True
        dolphin.dolphin_home_path = tmp
        dolphin.fullscreen = None  # Leave the source profile's display mode unchanged.
        dolphin.online_delay = LOCAL_DELAY
        logging.info("Slippi input delay: %d frames | AI reaction: %d frames", dolphin.online_delay, info.delay)
        config = session.SessionConfig(players={1:human,2:ai}, dolphin=dolphin)
        # Upstream moves the token. Only adjust the color after it lands.
        original = melee.MenuHelper.menu_helper_simple
        last = None
        def menu(self, gs, *args, **kwargs):
            nonlocal last
            if gs.menu_state != last:
                last = gs.menu_state
                status({'CHARACTER_SELECT':'Port 1 · Press A on N/A to join, pick your fighter, then press Start.',
                        'UNKNOWN_MENU':'Waiting for Dolphin…',
                        'STAGE_SELECT':'Select a stage in Dolphin.'}.get(last.name,'Dolphin · '+last.name.replace('_',' ').title()))
            result = original(self, gs, *args, **kwargs)
            if picker:
                picker.step(gs, args[0] if args else kwargs['controller'])
            return result
        melee.MenuHelper.menu_helper_simple = menu
        class GameLog(logging.Handler):
            def emit(self, record):
                if record.getMessage().startswith('Game '):
                    nonlocal last
                    last = None
                    status("Playing · "+record.getMessage())
        logging.getLogger().addHandler(GameLog())
        status('Starting Slippi Dolphin…')
        if not stopped.is_set():
            session.run_session(config, stopped)

if __name__ == '__main__':
    logging.basicConfig(level=logging.INFO, format='%(asctime)s %(message)s')
    try:
        play()
    except Exception as error:
        traceback.print_exc()
        status(str(error) or type(error).__name__)
        sys.exit(1)
