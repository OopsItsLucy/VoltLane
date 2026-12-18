import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

private struct PlatePreview:View {
    let art:PlateArt
    let text:String
    var image:CGImage? = nil
    var scale = 1.0, x = 0.5, y = 0.5
    private var photo:CGImage? {
        if let image {return image}
        guard let data=art.image,let source=CGImageSourceCreateWithData(data as CFData,nil) else {return nil}
        return CGImageSourceCreateImageAtIndex(source,0,nil)
    }
    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let h = size.height
            let small = art.compact
            let ink = Color(hex:art.ink)
            ZStack {
                Color(hex:art.fill)
                if art.theme == .picture,let photo {
                    let rect = PlateBitmap.frame(source:CGSize(width:photo.width,height:photo.height),view:size,
                                                scale:scale,x:x,y:y)
                    Image(decorative:photo,scale:1).resizable().frame(width:rect.width,height:rect.height)
                        .position(x:rect.midX,y:rect.midY)
                    Color.black.opacity(Double(art.shadow)/100)
                } else if art.theme == .aurora {
                    LinearGradient(colors:[.indigo.opacity(0.82),.clear,.mint.opacity(0.5)],startPoint:.bottomLeading,endPoint:.topTrailing)
                } else if art.theme == .coast {
                    LinearGradient(colors:[.orange.opacity(0.62),.clear,.cyan.opacity(0.42)],startPoint:.top,endPoint:.bottom)
                }
                if art.theme == .europe {
                    HStack(spacing:0) {
                        VStack(spacing:h*0.05) {
                            Circle().stroke(Color.yellow,style:StrokeStyle(lineWidth:h*0.042,dash:[h*0.03,h*0.037]))
                                .frame(width:h*0.26,height:h*0.26)
                            Text(art.tag).font(.sf(h*0.25,.bold)).foregroundStyle(.white).minimumScaleFactor(0.48)
                        }.frame(width:h*(small ? 0.37:0.51),height:h).background(Color(hex:"173D9C"))
                        Spacer(minLength:0)
                    }
                }
                if art.theme == .coast {
                    VStack {
                        Text("VoltLane").italic().font(.system(size:h*0.19,weight:.bold,design:.serif))
                            .foregroundStyle(Color(hex:"9B2941")).padding(.top,h*0.04)
                        Spacer()
                    }
                }
                Text(text).font(.system(size:h*(small ? 0.53:0.8),weight:.bold,design:.rounded))
                    .tracking(h*0.023).lineLimit(1).minimumScaleFactor(0.15)
                    .foregroundStyle(ink).shadow(color:.black.opacity(art.theme == .picture ? 0.86:0),radius:2)
                    .padding(.leading,art.theme == .europe ? h*0.48:0).padding(.horizontal,h*0.12)
                    .offset(y:art.theme == .coast ? h*0.075:0)
            }.frame(width:size.width,height:h).clipped()
                .clipShape(RoundedRectangle(cornerRadius:h*0.10,style:.continuous))
                .overlay(RoundedRectangle(cornerRadius:h*0.10,style:.continuous).strokeBorder(ink.opacity(0.48),lineWidth:max(1,h*0.022)))
        }.aspectRatio(art.compact ? 2 : 5.6,contentMode:.fit)
    }
}

struct PlateStudio:View {
    @EnvironmentObject private var g:Garage
    @ViewState private var expanded = false
    @ViewState private var picker:PhotosPickerItem?
    @ViewState private var file = false
    @ViewState private var crop:Source?
    @ViewState private var failed = false
    @ViewState private var busy = false
    @ViewState private var work:Task<Void,Never>?
    private struct Source:Identifiable { let id=UUID();let pixels:CGImage;let profile:String? }
    private var art:PlateArt {g.plateArt}
    private func edit(_ body:(inout PlateArt)->Void) {
        var next = art
        body(&next)
        guard next.valid, next != art else {return}
        g.plateArt = next
        if g.shot != .plate { g.camera(.plate) }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Button {
                expanded.toggle()
                g.camera(expanded ? .plate : .studio)
            } label:{
                HStack(spacing:12) {
                    PlatePreview(art:art,text:g.plateTitle).frame(width:art.compact ? 77 : 112)
                    VStack(alignment:.leading,spacing:3) {
                        Text(L("Kennzeichenstil")).font(.sf(14,.semibold))
                        Text(art.theme.name).font(.sf(12,.medium)).foregroundStyle(Color.textSoft)
                    }
                    Spacer(minLength:2)
                    Image(systemName:expanded ? "chevron.up":"chevron.down").font(.sf(13,.medium)).foregroundStyle(g.color)
                }.frame(minHeight:46).contentShape(Rectangle())
            }.buttonStyle(SpringPress()).accessibilityIdentifier("plate.style")
            if expanded { options }
        }
        .fileImporter(isPresented:$file,allowedContentTypes:[.image]) { result in
            guard let url = try? result.get() else { return }
            read {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let length = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,length<=45_000_000 else {throw PlateBitmap.Failure.invalid}
                return try Data(contentsOf:url,options:.mappedIfSafe)
            }
        }
        .onChange(of:picker) { _,item in
            guard let item else {return}
            picker = nil
            read { guard let data=try await item.loadTransferable(type:Data.self) else { throw PlateBitmap.Failure.invalid };return data }
        }
        .sheet(item:$crop) { image in
            PlateCrop(source:image.pixels,art:art,text:g.plateTitle) { newArt in
                guard g.aliasID == image.profile else {return}
                edit { $0 = newArt }
            }.presentationDetents([.medium,.large])
        }
        .onChange(of:g.aliasID){_,_ in crop=nil;work?.cancel();busy=false;expanded=false}
        .onDisappear{work?.cancel();busy=false}
    }
    private var options:some View {
        VStack(alignment:.leading,spacing:13){
            LazyVGrid(columns:[GridItem(.adaptive(minimum:84),spacing:7)],spacing:9) {
                ForEach(PlateTheme.allCases,id:\.rawValue) { theme in
                    Button {
                        if theme == .picture {
                            if art.image != nil {return}
                            file=true
                        } else { edit{$0.apply(theme)} }
                    } label:{
                        VStack(spacing:7) {
                            let sample = PlateArt(theme:theme,tag:art.tag,image:theme == .picture ? art.image:nil)
                            if theme == .picture && art.image==nil {
                                Image(systemName:"photo.badge.plus").font(.sf(17,.medium)).frame(height:21).foregroundStyle(g.color)
                            } else { PlatePreview(art:sample,text:"VOLT 2").frame(height:21) }
                            Text(theme.name).font(.sf(12,.medium)).lineLimit(1).minimumScaleFactor(0.73)
                        }.padding(.horizontal,7).frame(maxWidth:.infinity,minHeight:63)
                            .background(art.theme == theme ? g.color.opacity(0.12):.white.opacity(0.05),in:RoundedRectangle(cornerRadius:13))
                            .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(art.theme == theme ? g.color:.clear,lineWidth:1))
                    }.buttonStyle(SpringPress()).accessibilityIdentifier("plate."+theme.rawValue)
                }
            }
            if art.image == nil {
                HStack(spacing:6){
                    Choices(labels:[L("Breit"),L("Kompakt")],selected:art.compact ? 1:0){ i in edit{$0.compact = i==1} }
                    if art.theme == .europe {
                        Menu {
                            ForEach(PlateArt.tags,id:\.self) { tag in Button(tag){edit{$0.tag=tag}} }
                        } label:{ Text(art.tag).font(.sf(15,.semibold)).padding(.horizontal,8) }
                        .fixedSize()
                    }
                }
                swatches(L("Hintergrund"),PlateArt.paints,art.fill){ color in edit{$0.background=color} }
            }
            swatches(L("Schrift"),PlateArt.inks,art.ink){ color in edit{$0.customInk=color} }
            if art.image != nil {
                HStack {
                    Text(L("Abdunkeln")).font(.sf(13,.medium))
                    Slider(value:Binding(get:{Double(g.plateArt.shadow)},set:{ value in edit{$0.shadow=Int(value)} }),in:0...85,step:1)
                }
            }
            HStack(spacing:12) {
                PhotosPicker(selection:$picker,matching:.images) {
                    Label(L("Fotos"),systemImage:"photo").font(.sf(14,.medium))
                }
                Button {file=true} label:{Label(L("Datei"),systemImage:"folder").font(.sf(14,.medium))}
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                if art != PlateArt() {
                    Button { edit{$0=PlateArt()} } label:{Image(systemName:"arrow.counterclockwise").frame(width:38,height:40)}
                        .accessibilityLabel(L("Kennzeichen zurücksetzen"))
                }
            }.foregroundStyle(g.color).frame(minHeight:43)
            if failed { Hint(L("Das Foto konnte nicht geladen werden."),"exclamationmark.triangle",.orange) }
            Text(L("Bei aktivem WLAN-Abgleich wird nur der fertige Bildausschnitt übertragen. Das Original bleibt auf diesem Gerät."))
                .font(.sf(12,.medium)).foregroundStyle(Color.textSoft).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func swatches(_ name:String,_ list:[String],_ selected:String,_ action:@escaping(String)->Void)->some View {
        HStack(spacing:1) {
            Text(name).font(.sf(13,.medium)).minimumScaleFactor(0.8).lineLimit(1)
            Spacer(minLength:3)
            ForEach(list,id:\.self){ color in
                Button{ action(color) } label:{
                    Circle().fill(Color(hex:color)).overlay(Circle().strokeBorder(.white.opacity(0.22)))
                        .frame(width:23,height:23).padding(3).overlay(Circle().strokeBorder(selected==color ? g.color : .clear,lineWidth:1.6))
                        .frame(minWidth:32,minHeight:40)
                }.buttonStyle(SpringPress()).accessibilityLabel(name+" #"+color)
            }
        }
    }
    private func read(_ load:@escaping @Sendable () async throws->Data) {
        let owner=g.aliasID
        work?.cancel();failed=false;busy=true
        work=Task { @MainActor in
            defer {if !Task.isCancelled { busy=false }}
            do {
                let pic=try await Task.detached(priority:.userInitiated){try PlateBitmap.preview(try await load())}.value
                guard !Task.isCancelled,g.aliasID==owner else{return}
                crop=Source(pixels:pic,profile:owner)
            } catch { if !Task.isCancelled {failed=true} }
        }
    }
}

private struct PlateCrop:View {
    let source:CGImage
    let art:PlateArt
    let text:String
    let onSave:(PlateArt)->Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var compact=false
    @ViewState private var x=0.5
    @ViewState private var y=0.5
    @ViewState private var scale=1.0
    @ViewState private var start:CGPoint?
    @ViewState private var failed=false
    private var showing:PlateArt {
        var value=art
        value.apply(.picture);value.compact=compact
        return value
    }
    var body:some View {
        ScrollView{
            VStack(spacing:17){
                HStack{
                    Button(action:{dismiss()}) {Image(systemName:"xmark").frame(width:44,height:44)}.accessibilityLabel(L("Abbrechen"))
                    Spacer()
                    Text(L("Bildausschnitt")).font(.sf(18,.semibold))
                    Spacer()
                    Button(action:save) {Image(systemName:"checkmark.circle.fill").font(.sf(30,.medium)).frame(width:44,height:44)}
                        .accessibilityLabel(L("Übernehmen"))
                }
                Choices(labels:[L("Breit"),L("Kompakt")],selected:compact ? 1:0){compact = $0==1}
                GeometryReader { geo in
                    PlatePreview(art:showing,text:text,image:source,scale:scale,x:x,y:y)
                        .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { d in
                            let basis=start ?? CGPoint(x:x,y:y)
                            start=basis
                            let box=PlateBitmap.frame(source:CGSize(width:source.width,height:source.height),view:geo.size,scale:scale,x:x,y:y)
                            if box.width>geo.size.width+1 {x=max(0,min(1,basis.x-d.translation.width/(box.width-geo.size.width)))}
                            if box.height>geo.size.height+1 {y=max(0,min(1,basis.y-d.translation.height/(box.height-geo.size.height)))}
                        }.onEnded{ _ in start=nil })
                }.aspectRatio(compact ? 2:5.6,contentMode:.fit)
                HStack {
                    Image(systemName:"minus.magnifyingglass")
                    Slider(value:$scale,in:1...4).accessibilityLabel(L("Zoom"))
                    Image(systemName:"plus.magnifyingglass")
                }
                Text(L("Ziehe das Foto, bis der Ausschnitt passt.")).font(.sf(14)).foregroundStyle(Color.textSoft)
                if failed { Text(L("Das Foto konnte nicht geladen werden.")).foregroundStyle(.orange) }
            }.padding(20)
        }.background(Color.ink).preferredColorScheme(.dark)
        .onAppear { compact=art.compact }
        #if os(macOS)
        .frame(width:456,height:455)
        #endif
    }
    private func save(){
        do {
            var next=showing
            next.image=try PlateBitmap.crop(source,compact:compact,scale:scale,x:x,y:y)
            onSave(next);dismiss()
        }catch {failed=true}
    }
}
