import SwiftUI

struct HeadphoneEntry:Decodable,Identifiable {
    let id:String
    let brand:String
    let preamp:Double
    let params:[Double]
    let offset:Int?
    var parts:[String] {id.components(separatedBy:"/")}
    var model:String {parts[2]}
    var source:String {parts[0]}
    var fixture:String {parts[1]}
    var profile:Profile {
        let bands=stride(from:0,to:params.count,by:4).map{i in
            Band(hz:params[i+1],gain:params[i+2],q:params[i+3],kind:Int(params[i]))
        }
        return Profile(name:model+" · "+source,bands:bands,auto:false,trim:preamp,headphoneID:id)
    }
}

enum Headphones {
    static let entries:[HeadphoneEntry] = {
        guard let url=Bundle.main.url(forResource:"Headphones",withExtension:"json"),
              let data=try? Data(contentsOf:url),
              let rows=try? JSONDecoder().decode([HeadphoneEntry].self,from:data) else {return []}
        return rows
    }()
    static let index=Dictionary(uniqueKeysWithValues:entries.indices.map{(entries[$0].id,$0)})
    static let brands=Array(Set(entries.map{$0.brand})).sorted{$0.localizedStandardCompare($1) == .orderedAscending}
    static let searchKeys=entries.map{key($0.model+" "+$0.source+" "+$0.fixture)}
    static func key(_ s:String)->String {
        s.folding(options:[.diacriticInsensitive,.caseInsensitive],locale:Locale(identifier:"en_US_POSIX"))
            .filter{$0.isLetter || $0.isNumber}
    }
    static func item(_ id:String?)->HeadphoneEntry? {
        guard let id,let i=index[id] else {return nil}
        return entries[i]
    }
    private static let data:Data = {
        guard let url=Bundle.main.url(forResource:"Responses",withExtension:"bin") else {return Data()}
        return (try? Data(contentsOf:url,options:.mappedIfSafe)) ?? Data()
    }()
    static func samples(_ id:String?)->[(Double,Double)] {
        guard id != nil else {return HDMeasurement.samples}
        guard let offset=item(id)?.offset,offset>=0,offset+2*HDMeasurement.samples.count<=data.count else {return []}
        return HDMeasurement.samples.enumerated().map {i,pair in
            let j=offset+2*i
            let bits=UInt16(data[j]) | UInt16(data[j+1])<<8
            return (pair.0,Double(Int16(bitPattern:bits))/100)
        }
    }
}

final class LibrarySearch:ObservableObject,Identifiable {
    @Published var query="" {didSet {filter()}}
    @Published var brand="" {didSet {filter()}}
    @Published var measuredOnly=false {didSet {filter()}}
    @Published var selection:String?
    @Published private(set) var matches=[HeadphoneEntry]()
    init(selected:String?){
        selection=selected
        filter()
    }
    func filter(){
        let words=query.split(whereSeparator:{$0.isWhitespace}).map{Headphones.key(String($0))}.filter{!$0.isEmpty}
        matches=Headphones.entries.indices.compactMap{i in
            let entry=Headphones.entries[i]
            guard brand.isEmpty || entry.brand==brand,!measuredOnly || entry.offset != nil,
                  words.allSatisfy({Headphones.searchKeys[i].contains($0)}) else {return nil}
            return entry
        }
        if !matches.contains(where:{$0.id==selection}) {selection=matches.first?.id}
    }
}

// Fixed-height native rows let AppKit virtualize large catalogs without
// querying SwiftUI for row heights while it is already laying out a table.
struct CatalogTable<Row:View>:NSViewRepresentable {
    let ids:[String]
    @Binding var selection:String?
    let height:CGFloat
    let label:String
    var studio:StudioPalette?=nil
    @ViewBuilder let row:(String)->Row

    @MainActor final class Coordinator:NSObject,NSTableViewDataSource,NSTableViewDelegate {
        var parent:CatalogTable
        var updating=false
        init(_ parent:CatalogTable){self.parent=parent}
        func numberOfRows(in tableView:NSTableView)->Int {parent.ids.count}
        func tableView(_ table:NSTableView,viewFor column:NSTableColumn?,row:Int)->NSView? {
            let key=NSUserInterfaceItemIdentifier("CatalogRow")
            let content=parent.row(parent.ids[row])
            if let host=table.makeView(withIdentifier:key,owner:nil) as? NSHostingView<Row> {
                host.rootView=content
                return host
            }
            let host=NSHostingView(rootView:content)
            host.sizingOptions=[]
            host.identifier=key
            return host
        }
        func tableViewSelectionDidChange(_ notification:Notification){
            guard !updating,let table=notification.object as? NSTableView,
                  parent.ids.indices.contains(table.selectedRow) else {return}
            let id=parent.ids[table.selectedRow]
            if parent.selection != id {parent.selection=id}
        }
    }
    func makeCoordinator()->Coordinator {Coordinator(self)}
    func makeNSView(context:Context)->NSScrollView {
        context.coordinator.updating=true
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true
        scroll.autohidesScrollers=true
        let table=NSTableView()
        table.setAccessibilityLabel(label)
        table.headerView=nil
        table.style = .fullWidth
        table.usesAutomaticRowHeights=false
        table.rowHeight=height
        table.intercellSpacing = .zero
        table.allowsEmptySelection=false
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier(label))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource=context.coordinator
        table.delegate=context.coordinator
        scroll.documentView=table
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context){
        guard let table=scroll.documentView as? NSTableView else {return}
        if let studio {
            table.backgroundColor=NSColor(studio.panel)
            table.selectionHighlightStyle = .none
        }
        table.isEnabled=context.environment.isEnabled
        let coordinator=context.coordinator
        let changed=ids != coordinator.parent.ids || table.numberOfRows != ids.count
        coordinator.updating=true
        defer {coordinator.updating=false}
        coordinator.parent=self
        if changed {table.reloadData()}
        if let selection,let index=ids.firstIndex(of:selection) {
            if changed || table.selectedRow != index {
                table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
                if studio != nil {
                    DispatchQueue.main.async { [weak table] in
                        guard let table, table.selectedRow==index else {return}
                        table.scrollRowToVisible(index)
                    }
                } else {table.scrollRowToVisible(index)}
            }
        }
    }
}

struct LibraryBrowser:View {
    @ObservedObject var search:LibrarySearch
    @ObservedObject var m:Model
    var close:(()->Void)?=nil
    private var theme:StudioPalette? {m.studio ? StudioPalette(dark:m.studioDark):nil}
    var actionTitle="Apply preset"
    var apply:((Profile)->Void)?=nil
    @ViewBuilder var body:some View {
        if let theme {content.studioPopup(theme)}
        else {content.background(Color(white:0.085)).preferredColorScheme(.dark).tint(mint)}
    }
    private var content:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Image(systemName:"headphones").foregroundStyle(theme?.signal ?? mint).font(.title)
                Text("Headphone presets").font(.title2.bold())
                Spacer()
                Text("\(search.matches.count) presets").foregroundStyle(.secondary)
            }
            HStack {
                TextField("Search model, brand or source",text:$search.query)
                    .textFieldStyle(.roundedBorder)
                Toggle("Auto Flat available",isOn:$search.measuredOnly).toggleStyle(.checkbox)
                Button("Clear"){search.query="";search.brand="";search.measuredOnly=false}
            }
            .disabled(m.audition != nil)
            HStack(spacing:0) {
                CatalogTable(ids:[""]+Headphones.brands,
                             selection:Binding(get:{search.brand},set:{search.brand=$0 ?? ""}),
                             height:30,label:"Brands"){brand in
                    Text(brand.isEmpty ? "All brands (\(Headphones.brands.count))":brand)
                        .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10)
                }.frame(width:190)
                Divider()
                CatalogTable(ids:search.matches.map(\.id),selection:$search.selection,
                             height:48,label:"Headphone presets"){id in
                    if let entry=Headphones.item(id) {
                        HStack {
                            VStack(alignment:.leading,spacing:4){
                                Text(entry.model).fontWeight(.medium).lineLimit(1)
                                Text(entry.source+" · "+entry.fixture).font(.callout).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if entry.offset != nil {
                                Image(systemName:"waveform.path.ecg").foregroundStyle(theme?.signal ?? mint).help("Measurement included")
                            }
                            Text(String(format:"%.1f dB",entry.preamp)).monospacedDigit().foregroundStyle(.secondary).frame(width:66,alignment:.trailing)
                        }.padding(.horizontal,10)
                    }
                }.overlay {
                    if search.matches.isEmpty {Text("No matching presets").foregroundStyle(.secondary)}
                }
            }.disabled(m.audition != nil).frame(height:320).clipShape(RoundedRectangle(cornerRadius:9))
            if let entry=Headphones.item(search.selection) {
                Text(entry.model+" · "+entry.source+" · "+entry.fixture).font(.headline).lineLimit(2)
                Text(entry.offset==nil ? "EQ only. This source has no bundled raw measurement for Auto Flat or prediction." : "Includes the original measurement for Auto Flat and prediction.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Link("AutoEq catalog",destination:URL(string:"https://github.com/jaakkopasanen/AutoEq/tree/master/results")!)
                Spacer()
                if let close, let apply {
                Button("Cancel",action:close).keyboardShortcut(.cancelAction)
                Button(actionTitle){
                    if let item=Headphones.item(search.selection){apply(item.profile)}
                }.keyboardShortcut(.defaultAction).disabled(search.selection==nil)
                } else {
                LibraryActions(m:m,search:search)
                }
            }
        }.padding(22).frame(width:760)
    }
}
