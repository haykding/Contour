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

struct LibraryBrowser:View {
    @ObservedObject var search:LibrarySearch
    let close:()->Void
    let apply:(Profile)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack {
                Image(systemName:"headphones").foregroundStyle(mint).font(.title)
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
            HStack(spacing:0) {
                List(selection:Binding<String?>(get:{search.brand},set:{search.brand=$0 ?? ""})){
                    Text("All brands (\(Headphones.brands.count))").tag("")
                    ForEach(Headphones.brands,id:\.self){brand in Text(brand).tag(brand)}
                }.listStyle(.sidebar).frame(width:190)
                Divider()
                ScrollViewReader { scroll in
                List(search.matches,selection:$search.selection){entry in
                    HStack {
                        VStack(alignment:.leading,spacing:4){
                            Text(entry.model).fontWeight(.medium).lineLimit(1)
                            Text(entry.source+" · "+entry.fixture).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if entry.offset != nil {
                            Image(systemName:"waveform.path.ecg").foregroundStyle(mint).help("Measurement included")
                        }
                        Text(String(format:"%.1f dB",entry.preamp)).monospacedDigit().foregroundStyle(.secondary).frame(width:66,alignment:.trailing)
                    }.padding(.vertical,4).tag(entry.id)
                }.listStyle(.plain)
                .onAppear {
                    if let id=search.selection {scroll.scrollTo(id,anchor:.center)}
                }
                .onChange(of:search.matches.first?.id){_,_ in
                    if let id=search.selection {scroll.scrollTo(id,anchor:.center)}
                }
                .overlay {
                    if search.matches.isEmpty {Text("No matching presets").foregroundStyle(.secondary)}
                }
                }
            }.frame(height:320).clipShape(RoundedRectangle(cornerRadius:9))
            if let entry=Headphones.item(search.selection) {
                Text(entry.model+" · "+entry.source+" · "+entry.fixture).font(.headline).lineLimit(2)
                Text(entry.offset==nil ? "EQ only. This source has no bundled raw measurement for Auto Flat or prediction." : "Includes the original measurement for Auto Flat and prediction.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Link("AutoEq catalog",destination:URL(string:"https://github.com/jaakkopasanen/AutoEq/tree/master/results")!)
                Spacer()
                Button("Cancel",action:close).keyboardShortcut(.cancelAction)
                Button("Apply preset"){
                    if let item=Headphones.item(search.selection){apply(item.profile)}
                }.keyboardShortcut(.defaultAction).disabled(search.selection==nil)
            }
        }.padding(22).frame(width:760).background(Color(white:0.085)).preferredColorScheme(.dark).tint(mint)
    }
}
