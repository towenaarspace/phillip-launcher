import SwiftUI
import AppKit

@main struct Phillip:App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body:some Scene {
        Window("Phillip Launcher",id:"main"){
            Launcher().frame(width:1100,height:646).preferredColorScheme(.dark)
        }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
    }
}
struct Cut:Shape {
    func path(in rect:CGRect)->Path {
        var p=Path()
        p.addLines([CGPoint(x:15,y:0),CGPoint(x:rect.width-12,y:0),CGPoint(x:rect.width,y:rect.midY),CGPoint(x:rect.width-12,y:rect.height),CGPoint(x:0,y:rect.height),CGPoint(x:0,y:rect.midY)])
        p.closeSubpath()
        return p
    }
}
extension View {
    func card(opacity:Double=1)->some View {background(panel.opacity(opacity)).clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(line))}
}
struct Costume:Decodable {
    let name:String
    let hex:String
    var swatch:Color {
        let rgb=Int(hex,radix:16) ?? 0
        return Color(red:Double(rgb >> 16)/255,green:Double((rgb >> 8)&255)/255,blue:Double(rgb&255)/255)
    }
}
let wardrobe=(try? JSONDecoder().decode([String:[Costume]].self,
    from:Data(contentsOf:resources.appendingPathComponent("costumes.json")))) ?? [:]

struct Launcher:View {
    @ObservedObject var engine=Engine.shared
    @StateObject var downloads=Downloads()
    @AppStorage("ai") var ai="FOX"
    @AppStorage("matchup") var matchup="Any"
    @AppStorage("model") var model="diamond"
    @AppStorage("rankedOnly") var rankedOnly=false
    @AppStorage("delay") var delay=0
    @AppStorage("iso") var iso=""
    @AppStorage("useUnlocked") var useUnlocked=false
    @AppStorage("unlockedGame") var unlockedGame=""
    var detectedUnlocked:String {
        [Bundle.main.bundleURL.deletingLastPathComponent(),
         fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
         URL(fileURLWithPath:"/Applications")].map{$0.appendingPathComponent("MeleeUnlocked.app").path}
            .first{fm.isExecutableFile(atPath:$0+"/Contents/MacOS/MeleeUnlocked")} ?? ""
    }
    @AppStorage("dolphin") var dolphin=""
    @AppStorage("home") var home=""
    @AppStorage("device") var device="Auto"
    @AppStorage("sortField") var allSort=SortField.updated
    @AppStorage("descending") var allDescending=true
    @AppStorage("rankedSort") var rankedSort=SortField.rank
    @AppStorage("rankedDescending") var rankedDescending=false
    var sortField:SortField {rankedOnly ? rankedSort : allSort}
    var descending:Bool {rankedOnly ? rankedDescending : allDescending}
    @State var costumePreferences=UserDefaults.standard.dictionary(forKey:"costumesByFighter") as? [String:Int] ?? [:]
    private enum Page { case play, settings, dataManagement }
    @State private var page:Page = .play
    @State private var showLog=false
    var exe:String {
        let path=dolphin.isEmpty ? detectedApp : dolphin
        return Bundle(path:path)?.executablePath ?? path
    }
    var profile:String {dolphinProfile(exe)}
    var disc:String {iso.isEmpty ? detectedISO : iso}
    var fighters:[String] {Set(engine.catalog.models.flatMap{$0.characters}).sorted{title($0)<title($1)}}
    var byFighter:[Model] {
        engine.catalog.models.filter{$0.characters.contains(ai) && (!rankedOnly || $0.isRanked)}
    }
    func reconcileFilters() {
        if !opponents.contains(matchup) {matchup="Any"}
        if options.isEmpty {delay=0}
    }
    var opponents:[String] {Set(byFighter.flatMap{$0.opponents}).sorted{title($0)<title($1)}}
    var pool:[Model] {byFighter.filter{matchup=="Any" || $0.opponents.contains(matchup)}}
    var options:[Model] {pool.filter{delay==0 || $0.delay==delay}}
    var selected:Model? {
        let available=options
        return available.first{$0.name==model} ?? available.first{$0.name=="diamond"} ?? available.first
    }
    var body:some View {
        VStack(spacing:0){
            header
            Group {
                switch page {
                case .play:
                    HStack(spacing:16){setup.frame(width:320).card(opacity:0.88); library.card(opacity:0.80)}.disabled(engine.busy)
                case .settings:
                    settings.card()
                case .dataManagement:
                    DownloadList(store:downloads,engine:engine).card()
                }
            }.padding(.horizontal,26).padding(.vertical,18).frame(maxHeight:.infinity)
            HStack {
                if let t=engine.transfer {
                    Label("Downloading",systemImage:"arrow.down.circle").foregroundStyle(.white)
                    ProgressView(value:t.fraction).progressViewStyle(.linear).tint(redInk)
                        .frame(width:265).padding(.horizontal,8).accessibilityLabel("Model download")
                    Text("\(t.percent)%").bold().monospacedDigit().foregroundStyle(.white).frame(width:46)
                    Text("\(megabytes(t.done)) of \(megabytes(t.total))").monospacedDigit()
                } else {
                    if engine.busy {ProgressView().controlSize(.small)}
                    else {Circle().fill(engine.failed ? redInk:muted).frame(width:7,height:7)}
                    Text(engine.message).lineLimit(1).help(engine.message)
                }
                Spacer()
            }.foregroundStyle(engine.failed ? redInk:muted).padding(.horizontal,26).frame(height:44).background(.black)
        }.buttonStyle(.plain).tint(redInk).background {
            ZStack {
                Color(white:0.055)
                if page == .play {
                    RadialGradient(colors:[accent.opacity(0.36),.clear],center:UnitPoint(x:0.74,y:0.48),startRadius:20,endRadius:560)
                    portrait.frame(width:480,height:560)
                        .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.white,location:0.18),.init(color:.white,location:0.72),.init(color:.clear,location:0.94)],startPoint:.top,endPoint:.bottom))
                        .offset(x:232,y:52).opacity(0.68)
                }
            }.clipped().ignoresSafeArea()
        }
        .modifier(DownloadActions(store:downloads,busy:engine.busy))
        .task {
            while !Task.isCancelled {
                if !engine.busy {engine.checkCatalog()}
                do {try await Task.sleep(nanoseconds:3600_000_000_000)} catch {return}
            }
        }
        .onChange(of:engine.catalog.checked,initial:true){_,_ in
            if !fighters.contains(ai) {ai=fighters.first ?? "FOX";matchup="Any";delay=0}
            reconcileFilters()
        }
        .onChange(of:rankedOnly){_,_ in reconcileFilters()}
        .onChange(of:ai){_,_ in matchup="Any";delay=0}
        .onChange(of:matchup){_,_ in if !pool.contains(where:{$0.delay==delay}) {delay=0}}
        .onChange(of:selected?.name){_,new in if let new {model=new}}
    }
    var header:some View {
        HStack(spacing:17){
            UpdateButton()
            Button {
                if engine.busy {engine.stop()}
                else if let m=selected {
                    page = .play
                    if useUnlocked {
                        engine.start(["--unlocked",unlockedGame.isEmpty ? detectedUnlocked:unlockedGame,disc,m.name,ai,m.sha256])
                        return
                    }
                    let executable = exe
                    engine.start([executable,disc,home.isEmpty ? dolphinProfile(executable):home,m.name,ai,device,m.sha256,String(costumeIndex)])
                }
            } label:{
                HStack{Image(systemName:engine.busy ? "stop.fill":"play.fill");Text(engine.busy ? "STOP":"PLAY").tracking(1.5)}
                    .font(.system(size:17,weight:.heavy)).frame(width:150,height:42)
                    .background(LinearGradient(colors:[redInk,Color(red:0.77,green:0.01,blue:0.09)],startPoint:.leading,endPoint:.trailing),in:Cut())
            }.disabled(engine.stopping || (!engine.busy && selected==nil))
            Picker("Game",selection:$useUnlocked){
                Text("Slippi Dolphin").tag(false)
                Text("Melee Unlocked").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width:260).disabled(engine.busy)
                .help("Melee Unlocked is experimental and requires the standalone Mac game.")
            Spacer()
            if page == .play {
                Toggle("Ranked Models Only",isOn:$rankedOnly)
                    .toggleStyle(.switch).controlSize(.small).font(.system(size:13,weight:.semibold))
                    .disabled(engine.busy)
                    .help("Show Bronze through Super Grandmaster. Hide legacy and specialist models.")
                Button {page = .settings} label:{
                    Image(systemName:"gearshape").font(.title2).foregroundStyle(muted)
                }.help("Settings").accessibilityLabel("Settings")
            } else {
                if page == .dataManagement {
                    Button {page = .settings} label:{Label("Settings",systemImage:"chevron.left")}
                }
                Button("Done"){page = .play}.buttonStyle(.bordered).keyboardShortcut(.cancelAction)
            }
        }.padding(.horizontal,24).padding(.top,14).frame(height:84)
        .background(LinearGradient(colors:[Color(red:0.32,green:0.015,blue:0.05),Color(red:0.095,green:0.025,blue:0.035)],startPoint:.leading,endPoint:.trailing).ignoresSafeArea())
    }
    var costumes:[Costume] { wardrobe[ai] ?? [] }
    var costumeIndex:Int {
        let saved=costumePreferences[ai] ?? 0
        return costumes.indices.contains(saved) ? saved:0
    }
    var colorPicker:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack {
                Text("AI color").foregroundStyle(muted)
                Spacer()
                Text(costumes[costumeIndex].name+(costumeIndex==0 ? " · Default":"")).fontWeight(.semibold)
            }.font(.system(size:13))
            HStack(spacing:11) {
                ForEach(costumes.indices,id:\.self) { i in
                    let item=costumes[i]
                    let chosen=i==costumeIndex
                    Button {
                        costumePreferences[ai]=i
                        UserDefaults.standard.set(costumePreferences,forKey:"costumesByFighter")
                    } label:{
                        Circle().fill(item.swatch).frame(width:21,height:21)
                            .overlay(Circle().stroke(.white.opacity(0.35),lineWidth:1))
                            .padding(4)
                            .overlay(Circle().stroke(chosen ? .white:.clear,lineWidth:2))
                            .contentShape(Rectangle())
                    }.help(item.name+(i==0 ? " · Default":""))
                        .accessibilityLabel(item.name).accessibilityAddTraits(chosen ? .isSelected:[])
                }
            }
        }
    }
    var portrait:Portrait {Portrait(fighter:ai,costume:costumeIndex)}
    var accent:Color {costumes.indices.contains(costumeIndex) ? costumes[costumeIndex].swatch : redInk}
    func download(_ item:Model) {
        model=item.name
        engine.start(["--download",item.name,ai,item.sha256])
    }
    var setup:some View {
        VStack(alignment:.leading,spacing:0){
            LinearGradient(colors:[Color(red:0.22,green:0.025,blue:0.04),accent.opacity(0.72)],startPoint:.leading,endPoint:.trailing)
                .frame(height:116)
                .overlay(alignment:.topTrailing) {
                    portrait.frame(width:146,height:188,alignment:.topTrailing)
                }
                .clipped()
                .overlay(LinearGradient(stops:[.init(color:.black.opacity(0.6),location:0),.init(color:.black.opacity(0.44),location:0.49),.init(color:.clear,location:0.69)],startPoint:.leading,endPoint:.trailing))
                .overlay(alignment:.leading){
                    VStack(alignment:.leading,spacing:6){
                        Text("P2    /    PHILLIP II").tracking(1.5).font(.system(size:11,weight:.heavy))
                        Text(title(ai)).font(.system(size:30,weight:.black)).minimumScaleFactor(0.56).lineLimit(2)
                    }.frame(width:157,alignment:.leading).padding(.leading,18)
                }
            VStack(alignment:.leading,spacing:11){
                choice("AI character",value:title(ai)){
                    ForEach(fighters,id:\.self){f in Button(title(f)){ai=f}}
                }
                if useUnlocked {
                    Text("Local VS · Set port 2 to CPU and choose \(title(ai)) in-game.").font(.callout).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                } else if !costumes.isEmpty {colorPicker}
                choice("Trained against",value:matchup=="Any" ? "Any character":title(matchup)){
                    Button("Any character"){matchup="Any"}
                    ForEach(opponents,id:\.self){f in Button(title(f)){matchup=f}}
                }
                choice("Reaction delay",value:delay==0 ? "All timings":"\(delay) frames"){
                    Button("All timings"){delay=0}
                    ForEach(Set(pool.map{$0.delay}).sorted(),id:\.self){d in Button("\(d) frames"){delay=d}}
                }
                Spacer(minLength:0)
                Label(useUnlocked ? "Port 1  ·  SDL controller or keyboard" : "Port 1  ·  Pick your fighter in Dolphin",systemImage:"gamecontroller.fill").foregroundStyle(muted).font(.system(size:13))
            }.padding(20)
        }
    }
    func choice<C:View>(_ label:String,value:String,@ViewBuilder content:()->C)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(label).foregroundStyle(muted).font(.system(size:13,weight:.medium))
            Menu(content:content,label:{
                HStack{Text(value).font(.system(size:15,weight:.semibold));Spacer();Image(systemName:"chevron.up.chevron.down").font(.caption).foregroundStyle(muted)}
                    .padding(.horizontal,12).frame(height:36).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:6))
            }).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true)
        }
    }
    func heading(_ field:SortField,width:CGFloat?=nil)->some View {
        Button {
            let reverse = sortField == field ? !descending : field.descendingFirst
            if rankedOnly {
                rankedDescending=reverse
                rankedSort=field
            } else {
                allDescending=reverse
                allSort=field
            }
        } label:{
            HStack(spacing:4){
                Text(field.rawValue.uppercased())
                Image(systemName:sortField == field ? (descending ? "chevron.down":"chevron.up"):"chevron.up.chevron.down")
                    .font(.system(size:9,weight:.bold))
            }.frame(width:width,alignment:field == .model ? .leading:.trailing)
                .foregroundStyle(sortField == field ? redInk:muted).contentShape(Rectangle())
        }.help(field == .updated ? "Sort by model file update time (UTC)" : "Sort by "+field.rawValue.lowercased())
    }
    var library:some View {
        let rows=sortField.order(options,fighter:ai,descending:descending)
        let active=selected
        return VStack(alignment:.leading,spacing:0){
            HStack{
                Text("Skill level").font(.system(size:19,weight:.bold))
                Spacer()
                Text("\(rows.count) of \(engine.catalog.models.count) models").foregroundStyle(muted)
                Spacer()
                Text(engine.catalogStatus).font(.system(size:12)).foregroundStyle(engine.checkFailed ? redInk:muted)
                if let skipped=engine.catalog.omitted, skipped>0 { Text("\(skipped) incompatible").font(.caption) }
                Button {engine.checkCatalog()} label:{
                    Label("Refresh",systemImage:"arrow.clockwise").font(.system(size:13,weight:.semibold))
                        .padding(.horizontal,10).padding(.vertical,6).background(redInk.opacity(0.12),in:RoundedRectangle(cornerRadius:6))
                }.disabled(engine.checking).help("Check Hugging Face for compatible models. No weights are downloaded.")
            }.padding(.horizontal,20).frame(height:54)
            HStack(spacing:10) {
                heading(rankedOnly ? .rank : .model)
                Spacer()
                heading(.updated,width:96)
                heading(.size,width:78)
                heading(.cached,width:68)
                heading(.delay,width:57)
                heading(.rating,width:66)
            }.font(.system(size:11,weight:.bold)).padding(.horizontal,22).frame(height:32).background(.black.opacity(0.23))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing:2){
                        ForEach(rows,id:\.name){m in row(m,picked:m.name==active?.name).id(m.name)}
                    }.padding(8)
                }.overlay {
                    if rows.isEmpty && rankedOnly {
                        VStack(spacing:12) {
                            Text("No ranked models for "+title(ai)).font(.headline)
                            Text("Choose another AI character or include specialist models.").foregroundStyle(muted)
                            Button("Show all models"){rankedOnly=false}.buttonStyle(.bordered)
                        }
                    }
                }.onChange(of:rows.map{$0.name}){_,names in
                    if let first=names.first {proxy.scrollTo(first,anchor:.top)}
                }
            }
            Divider()
            if let m=selected {
                VStack(alignment:.leading,spacing:6){
                    HStack{
                        RankBadge(model:m)
                        Text(m.label).font(.headline).lineLimit(1)
                        Spacer()
                        if let t=engine.transfer {
                            Text("Downloading · \(t.percent)%").monospacedDigit().foregroundStyle(redInk)
                        } else {
                            let local=m.cached
                            if local {
                                Label("Cached · "+megabytes(m.size),systemImage:"checkmark.circle").foregroundStyle(muted).fixedSize()
                            } else {
                                Button {download(m)} label:{
                                    Label("Download · "+megabytes(m.size),systemImage:"arrow.down.circle.fill")
                                        .font(.system(size:13,weight:.bold)).padding(.horizontal,12).padding(.vertical,6)
                                        .background(redInk.opacity(0.15),in:RoundedRectangle(cornerRadius:7))
                                }.foregroundStyle(redInk).fixedSize().help("Download without starting a game")
                            }
                            if let file=downloads.entry(m) {
                                Button {downloads.reveal(file)} label:{Image(systemName:"folder")}.help("Show in Finder")
                                Button {downloads.pending=file} label:{Image(systemName:"trash").foregroundStyle(redInk)}.help("Move to Trash")
                            }
                        }
                    }
                    Text("Trained against " + (m.opponents.count>4 ? "\(m.opponents.count) characters":m.opponents.map(title).joined(separator:", "))).foregroundStyle(muted).lineLimit(1).help(m.opponents.map(title).joined(separator:", "))
                }.padding(.horizontal,20).frame(height:72).background(.black.opacity(0.16))
            }
        }
    }
    func row(_ m:Model,picked:Bool)->some View {
        let local=m.cached
        return Button {model=m.name} label:{
            HStack(spacing:10){
                Image(systemName:picked ? "checkmark.circle.fill":"circle").foregroundStyle(picked ? redInk:Color(white:0.4))
                RankBadge(model:m)
                Text(m.label).fontWeight(picked ? .bold:.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                Text(m.updateDate).monospacedDigit().frame(width:96,alignment:.trailing).foregroundStyle(muted)
                Text(megabytes(m.size)).monospacedDigit().frame(width:78,alignment:.trailing)
                Image(systemName:local ? "checkmark.circle.fill":"arrow.down.circle")
                    .foregroundStyle(local ? redInk:muted).frame(width:68)
                    .help(local ? "Cached on this Mac":"Select to download or press Play")
                Text("\(m.delay) fr").frame(width:57,alignment:.trailing).foregroundStyle(muted)
                Text(m.ratings?[ai].map{String($0)} ?? "—").monospacedDigit().frame(width:66,alignment:.trailing)
            }.padding(.horizontal,14).frame(height:36).background(picked ? redInk.opacity(0.17):Color.clear,in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle())
        }.help(m.name+" · "+m.opponents.map(title).joined(separator:", "))
        .contextMenu {
            if let item=downloads.entry(m) {
                Button("Show in Finder",systemImage:"folder"){downloads.reveal(item)}
                Button("Move to Trash",systemImage:"trash",role:.destructive){downloads.pending=item}
                    .disabled(engine.busy)
            } else {
                Button("Download model",systemImage:"arrow.down.circle"){download(m)}.disabled(engine.busy)
                Button("Open Models Folder",systemImage:"folder"){downloads.reveal()}
            }
        }
    }
    func pathRow(_ label:String,_ value:Binding<String>,_ auto:String,folder:Bool=false)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(label).font(.headline)
            HStack {
                Text(value.wrappedValue.isEmpty ? (auto.isEmpty ? "Choose a path":auto):value.wrappedValue).lineLimit(1).truncationMode(.middle).foregroundStyle(muted)
                Spacer()
                Button("Auto"){value.wrappedValue=""}.disabled(value.wrappedValue.isEmpty)
                Button("Choose…"){
                    let p=NSOpenPanel()
                    p.canChooseDirectories=folder;p.canChooseFiles = !folder
                    if p.runModal() == .OK,let url=p.url {value.wrappedValue=url.path}
                }
            }.buttonStyle(.bordered)
        }
    }
    var settings:some View {
        VStack(alignment:.leading,spacing:18){
            HStack {
                Text("Game files & controller").font(.title2.bold())
                Spacer()
                Button {page = .dataManagement} label:{
                    Label("Data Management",systemImage:"externaldrive")
                }.buttonStyle(.bordered)
                Button {showLog=true} label:{Label("Launch log",systemImage:"terminal")}.buttonStyle(.bordered)
            }
            Group {
                if useUnlocked {
                    pathRow("MeleeUnlocked.app  ·  Standalone 1.0.19 (experimental)",$unlockedGame,detectedUnlocked)
                } else {
                    pathRow(dolphin.isEmpty ? "Slippi Dolphin  ·  Follows Slippi Launcher" : "Slippi Dolphin  ·  Manual", $dolphin,detectedApp)
                }
                pathRow("Melee ISO  ·  NTSC 1.02",$iso,detectedISO)
                if useUnlocked {
                    Text("Requires macOS 15 or newer and Rosetta. Use an SDL controller or keyboard. This build does not support the GameCube adapter. Select the matching CPU fighter and color in local VS.").foregroundStyle(muted)
                } else {
                    pathRow("Dolphin User folder",$home,profile,folder:true)
                    Picker("Port 1",selection:$device){Text("Use Dolphin settings").tag("Auto");Text("GameCube adapter").tag("Adapter");Text("Standard controller").tag("Standard")}.frame(width:330)
                }
            }.disabled(engine.busy)
            Text("Phillip uses a temporary copy of your configuration for each session. Close any other games using the same adapter.").foregroundStyle(muted)
            Spacer()
            Button("Show Phillip files in Finder"){try? fm.createDirectory(at:root,withIntermediateDirectories:true);NSWorkspace.shared.open(root)}.foregroundStyle(redInk)
        }.padding(26)
        .sheet(isPresented:$showLog){logs.frame(width:860,height:440)}
    }
    var logs:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{Text("Launch log").font(.title2.bold());Spacer();Button("Copy log"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(engine.log,forType:.string)}.buttonStyle(.bordered)
                Button("Done"){showLog=false}.keyboardShortcut(.cancelAction).buttonStyle(.borderedProminent)
            }
            ScrollView{Text(engine.log.isEmpty ? "The log will appear when you download a model or start a match.":engine.log).textSelection(.enabled).font(.system(size:12,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)}.defaultScrollAnchor(.bottom)
        }.padding(22)
    }
}
