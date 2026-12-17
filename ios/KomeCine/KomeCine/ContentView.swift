import AVFoundation
import SwiftUI

private enum Design {
    static let background = Color(red: 0.035, green: 0.043, blue: 0.055)
    static let surface = Color(red: 0.09, green: 0.105, blue: 0.12)
    static let accent = Color.accentColor
}

struct ContentView: View {
    @StateObject private var library = LocalLibrary(defaults:PlayerDebugEnvironment.defaults)
    @StateObject private var auth = AuthManager()
    @StateObject private var sync = CloudSync()
    @StateObject private var playback = PlaybackCoordinator()
    @StateObject private var downloads = PlayerDebugEnvironment.enabled ? OfflineDownloads(defaults:PlayerDebugEnvironment.defaults,identifier:"app.komecine.preview-downloads") : OfflineDownloads.shared
    @State private var prepared = false
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TabView {
            NavigationStack { HomeView() }.tabItem { Label("Trang chủ", systemImage:"house.fill") }
            NavigationStack { SearchView() }.tabItem { Label("Khám phá", systemImage:"magnifyingglass") }
            NavigationStack { LibraryView() }.tabItem { Label("Thư viện", systemImage:"square.stack.fill") }
        }
        .environmentObject(library).environmentObject(auth).environmentObject(sync).environmentObject(playback).environmentObject(downloads).tint(Design.accent).preferredColorScheme(.dark)
            .overlay(alignment:.bottom) {
                if playback.movie != nil, playback.player != nil, !playback.isExpanded { PlayerMiniBar().environmentObject(playback).padding(.horizontal,8).padding(.bottom,52) }
            }
            .fullScreenCover(isPresented:$playback.isExpanded,onDismiss:{ playback.presentationDidDismiss() }) { PlayerScreen().environmentObject(playback).environmentObject(library).environmentObject(downloads) }
            .onAppear { guard !prepared else { return }; prepared = true; sync.configure(library:library,auth:PlayerDebugEnvironment.enabled ? nil : auth); playback.configure(library:library,sync:sync); downloads.setAccount(PlayerDebugEnvironment.enabled ? nil : auth.userID); if !PlayerDebugEnvironment.enabled { downloads.restoreTasks() }; playback.offlineURL = { [weak downloads = downloads] movie, source in downloads?.localURL(movie:movie,source:source) }; if !PlayerDebugEnvironment.enabled, auth.token != nil { sync.activate(auth.userID,previousID:nil) }
                #if DEBUG
                Task { await LibraryDebugPreview.prepareIfRequested(library) }
                PlayerDebugPreview.openIfRequested(playback)
                #endif
            }
            .onChange(of: auth.userID) { oldValue, newValue in guard !PlayerDebugEnvironment.enabled else { return }; playback.stop(); downloads.setAccount(newValue); sync.activate(newValue,previousID:oldValue) }
            .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await sync.synchronize() } } else if phase == .background { sync.saveProgressNow() } }
    }
}


private struct PlayerMiniBar: View {
    @EnvironmentObject private var playback: PlaybackCoordinator
    var body: some View {
        HStack(spacing:8) {
            Button { playback.expand() } label: {
                HStack(spacing:10) {
                    PlayerSurface(presentation:playback.presentation,player:playback.player,expanded:false).frame(width:76,height:44).clipShape(RoundedRectangle(cornerRadius:6)).allowsHitTesting(false)
                    VStack(alignment:.leading,spacing:3) {
                        Text(playback.movie?.name ?? "").lineLimit(1).font(.caption.bold())
                        Text(playback.source?.name ?? "").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:0)
                }
            }.accessibilityIdentifier("mini.expand").buttonStyle(.plain)
            Button { playback.togglePlayback() } label: { Image(systemName:playback.isPlaying ? "pause.fill" : "play.fill").frame(width:44,height:44) }.accessibilityLabel(playback.isPlaying ? "Tạm dừng" : "Phát").accessibilityIdentifier("mini.play")
            Button { playback.stop() } label: { Image(systemName:"xmark").frame(width:44,height:44) }.accessibilityLabel("Đóng").accessibilityIdentifier("mini.close")
        }.padding(8).background(Design.surface,in:RoundedRectangle(cornerRadius:12))
    }
}

struct Poster: View {
    let url: String?
    var fallbackURL: String? = nil
    var alternateURL: String? = nil
    var loadsWhenVisible = false
    var loader = PosterImageLoader.shared
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var attempt = 0
    @State private var isVisible = false
    @State private var loadedRequest: Request?
    private struct Request: Equatable {
        let url: String?
        let fallbackURL: String?
        let alternateURL: String?
        let attempt: Int
    }
    private var request: Request {
        Request(url: url, fallbackURL: fallbackURL, alternateURL: alternateURL, attempt: attempt)
    }
    private var shouldLoad: Bool { !loadsWhenVisible || isVisible }
    var body: some View {
        let taskRequest = shouldLoad ? request : nil
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else {
                ZStack {
                    Design.surface
                    if isLoading { ProgressView().tint(.white.opacity(0.5)) }
                    else {
                        Image(systemName:"film").font(.title2).foregroundStyle(.white.opacity(0.23))
                    }
                }
            }
        }
        .clipped()
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if image == nil && !isLoading {
                Button("Tải lại ảnh") { attempt += 1 }
                    .font(.caption2).foregroundStyle(.white.opacity(0.7)).padding(8)
            }
        }
        .onGeometryChange(for: Bool.self) { geometry in
            guard loadsWhenVisible else { return true }
            guard let viewport = geometry.bounds(of: .scrollView) else { return false }
            let intersection = CGRect(origin: .zero, size: geometry.size).intersection(viewport)
            return !intersection.isNull && intersection.width > 0 && intersection.height > 0
        } action: { isVisible = $0 }
        .task(id: taskRequest) {
            // Lazy containers can create offscreen views before they become visible.
            guard let request = taskRequest, !Task.isCancelled, loadedRequest != request else { return }
            image = nil; loadedRequest = nil; isLoading = true
            let loaded = await loader.load(url: request.url, fallbackURL: request.fallbackURL, alternateURL: request.alternateURL)
            guard !Task.isCancelled else { return }
            image = loaded; isLoading = false
            if loaded != nil { loadedRequest = request }
        }
    }
}

private struct MovieEntryLink<Label: View>: View {
    let movie: Movie
    let ranking: RankedMovie?
    let label: Label

    init(movie: Movie, ranking: RankedMovie? = nil, @ViewBuilder label: () -> Label) {
        self.movie = movie; self.ranking = ranking; self.label = label()
    }

    var body: some View {
        NavigationLink { MovieEntryView(movie:movie,ranking:ranking) } label: { label }
            .buttonStyle(.plain)
    }
}

private struct MovieEntryView: View {
    let movie: Movie
    let ranking: RankedMovie?
    @EnvironmentObject private var library: LocalLibrary
    @EnvironmentObject private var playback: PlaybackCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var showingDetails = false
    @State private var resolvedDetail: MovieDetail?
    @State private var error: String?
    @State private var completed = false

    var body: some View {
        Group {
            if showingDetails { MovieDetailView(movie:resolvedDetail?.movie ?? movie,initialDetail:resolvedDetail) }
            else if let error {
                ContentUnavailableView { Label(movie.name,systemImage:"film") } description: { Text(error) } actions: {
                    Button("Thử lại") { Task { await open() } }
                }
            } else { ProgressView("Đang mở phim…") }
        }
        .background(Design.background.ignoresSafeArea())
        .task { guard !completed else { return }; await open() }
    }

    private func open() async {
        let accountID = library.accountID
        error = nil
        if ranking == nil, library.progress[movie.id] == nil {
            completed = true; showingDetails = true
            return
        }
        if playback.movie?.id == movie.id, playback.player != nil {
            completed = true
            playback.play()
            playback.expand()
            dismiss()
            return
        }
        do {
            let detail: MovieDetail
            if let ranking { detail = try await APIClient.shared.resolveRanking(ranking) }
            else { detail = try await APIClient.shared.detail(movie.slug) }
            guard !Task.isCancelled, library.accountID == accountID else { return }
            completed = true
            if library.progress[detail.id] != nil, let source = library.resumeSource(in:detail) {
                playback.open(movie:detail.movie,source:source,sources:detail.sources,description:detail.description)
                playback.play()
                dismiss()
            } else {
                resolvedDetail = detail
                showingDetails = true
            }
        } catch {
            guard !Task.isCancelled, library.accountID == accountID else { return }
            self.error = error.localizedDescription
        }
    }
}

private struct MovieCard: View {
    let movie: Movie
    var loadsPosterWhenVisible = false
    @EnvironmentObject private var library: LocalLibrary
    var body: some View {
        MovieEntryLink(movie:movie) {
            VStack(alignment:.leading,spacing:7) {
                Poster(url:library.posterFallbacks[movie.id] ?? movie.posterURL, fallbackURL:movie.backdropURL, alternateURL:movie.posterURL, loadsWhenVisible:loadsPosterWhenVisible).frame(width:122,height:174).clipShape(RoundedRectangle(cornerRadius:10))
                Text(movie.name).font(.system(size:13,weight:.semibold)).lineLimit(2).multilineTextAlignment(.leading).frame(width:122,alignment:.leading)
                if let year=movie.year { Text(String(year)).font(.caption2).foregroundStyle(.secondary) }
            }.foregroundStyle(.white).frame(width:122,alignment:.topLeading)
                // Keep scaled artwork from intercepting taps on neighboring cards.
                .contentShape(.interaction, Rectangle())
        }.buttonStyle(.plain)
    }
}

private struct MovieShelf: View {
    let title: String
    let subtitle: String
    let movies: [Movie]
    var body: some View {
        if !movies.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                HStack(alignment:.bottom) { VStack(alignment:.leading,spacing:4) { Text(title).font(.title3.bold()); Text(subtitle).font(.caption).foregroundStyle(.secondary) }; Spacer() }
                    .padding(.horizontal,20)
                ScrollView(.horizontal,showsIndicators:false) { LazyHStack(alignment:.top,spacing:12) { ForEach(movies) { MovieCard(movie:$0) } }.padding(.horizontal,20) }
            }.padding(.top,26)
        }
    }
}

private struct RankingShelf: View {
    let title: String
    let items: [RankedMovie]
    var body: some View {
        if !items.isEmpty {
            VStack(alignment:.leading,spacing:14) {
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.title3.bold())
                    Text("Theo RoPhim · Hôm nay").font(.caption).foregroundStyle(.secondary)
                }.padding(.horizontal,20)
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(alignment:.top,spacing:12) {
                        ForEach(items) { item in
                            MovieEntryLink(movie:item.movie,ranking:item) {
                                VStack(alignment:.leading,spacing:7) {
                                    ZStack(alignment:.bottomLeading) {
                                        Poster(url:item.movie.posterURL, fallbackURL:item.movie.backdropURL).frame(width:122,height:174).clipShape(RoundedRectangle(cornerRadius:10))
                                        Text(String(item.rank)).font(.system(size:38,weight:.black)).foregroundStyle(.white).shadow(color:.black,radius:4).padding(.leading,7).padding(.bottom,2)
                                    }
                                    Text(item.movie.name).font(.system(size:13,weight:.semibold)).lineLimit(2).multilineTextAlignment(.leading).frame(width:122,alignment:.leading)
                                    if let year=item.movie.year { Text(String(year)).font(.caption2).foregroundStyle(.secondary) }
                                }.foregroundStyle(.white).frame(width:122,alignment:.topLeading)
                                    .contentShape(.interaction, Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("ranking-\(item.type)-\(item.rank)")
                        }
                    }.padding(.horizontal,20)
                }
            }.padding(.top,26)
        }
    }
}

private struct RankingDetailView: View {
    let item: RankedMovie
    @State private var detail: MovieDetail?
    @State private var error: String?
    var body: some View {
        Group {
            if let detail { MovieDetailView(movie:detail.movie, initialDetail:detail) }
            else if let error {
                ContentUnavailableView { Label(item.movie.name,systemImage:"film") } description: { Text(error) } actions: { Button("Thử lại") { Task { await load() } } }
            } else { ProgressView("Đang tìm nguồn phim…") }
        }.background(Design.background.ignoresSafeArea()).task { await load() }
    }
    private func load() async {
        error=nil
        do { detail=try await APIClient.shared.resolveRanking(item) }
        catch { self.error=error.localizedDescription }
    }
}

private struct Hero: View {
    let movie: Movie
    let width: CGFloat
    var featured: RankedMovie? = nil
    @EnvironmentObject private var library: LocalLibrary
    @EnvironmentObject private var playback: PlaybackCoordinator
    @State private var isOpening = false
    @State private var playbackError: String?
    var body: some View {
        ZStack(alignment:.bottomLeading) {
            Poster(url:movie.backdropURL, fallbackURL:movie.posterURL).frame(width:width,height:400).clipped().accessibilityHidden(true)
            LinearGradient(colors:[.clear,Design.background.opacity(0.3),Design.background],startPoint:.center,endPoint:.bottom).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:10) {
                Text("NỔI BẬT HÔM NAY").font(.system(size:10,weight:.bold)).tracking(2).foregroundStyle(Design.accent)
                if featured != nil { Text("Theo RoPhim").font(.caption2).foregroundStyle(.white.opacity(0.7)) }
                Text(movie.name).font(.system(size:31,weight:.bold)).lineLimit(2)
                Text([movie.originName,movie.year.map(String.init)].compactMap{$0}.filter{!$0.isEmpty}.joined(separator:"  ·  ")).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                HStack(spacing:14) {
                    Button { Task { await play() } } label: {
                        Label(isOpening ? "Đang tải" : "Xem ngay",systemImage:"play.fill").font(.subheadline.bold()).padding(.horizontal,18).padding(.vertical,11).background(Design.accent,in:Capsule()).foregroundStyle(.black)
                    }.disabled(isOpening)
                    NavigationLink {
                        if let featured { RankingDetailView(item:featured) } else { MovieDetailView(movie:movie) }
                    } label: { Text("Chi tiết").font(.subheadline.bold()).foregroundStyle(.white) }
                }.padding(.top,5)
                if let playbackError { Text(playbackError).font(.caption).foregroundStyle(.white) }
            }.padding(.horizontal,20).padding(.bottom,20)
        }.frame(width:width,height:400).clipped().foregroundStyle(.white).buttonStyle(.plain)
    }
    private func play() async {
        isOpening = true
        playbackError = nil
        defer { isOpening = false }
        do {
            let detail: MovieDetail
            if let featured { detail = try await APIClient.shared.resolveRanking(featured) }
            else { detail = try await APIClient.shared.detail(movie.slug) }
            let playableMovie = detail.movie
            guard let source = library.resumeSource(in:detail) else { playbackError = "Phim này hiện chưa có nguồn phát."; return }
            playback.open(movie:playableMovie,source:source,sources:detail.sources,description:detail.description)
        } catch { playbackError = error.localizedDescription }
    }
}

private struct FeaturedCarousel: View {
    private struct AutoAdvanceID: Equatable {
        let selected: Int
        let itemIDs: [String]
        let scenePhase: ScenePhase
    }

    let items: [RankedMovie]
    let width: CGFloat
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected = 0
    var body: some View {
        TabView(selection:$selected) {
            ForEach(Array(items.enumerated()),id:\.element.id) { index,item in
                Hero(movie:item.movie,width:width,featured:item).tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode:.never))
        .frame(width:width,height:400)
        .overlay(alignment:.topTrailing) {
            if items.count > 1 { Text("\(min(selected + 1,items.count)) / \(items.count)").font(.caption.bold()).padding(.horizontal,10).padding(.vertical,5).background(.black.opacity(0.45),in:Capsule()).padding(16).accessibilityLabel("Phim nổi bật \(min(selected + 1,items.count)) trên \(items.count)") }
        }
        .accessibilityIdentifier("featured-carousel")
        .onChange(of:items.map(\.id)) { _,_ in selected=0 }
        .task(id:AutoAdvanceID(selected:selected,itemIDs:items.map(\.id),scenePhase:scenePhase)) {
            guard items.count > 1, scenePhase == .active else { return }
            do { try await Task.sleep(for:.seconds(5)) }
            catch { return }
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration:0.4)) {
                selected = (selected + 1) % items.count
            }
        }
    }
}

private struct KomeCineMascotSprite: View {
    var body: some View {
        GeometryReader { geometry in
            let edge = geometry.size.height
            Image("KomeCineMascotMotionFirst")
                .resizable()
                .interpolation(.high)
                .frame(width: edge * 3, height: edge)
                .frame(width: edge, height: edge, alignment: .leading)
                .clipped()
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

private final class KomeCineMascotPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

private struct KomeCineMascotVideo: UIViewRepresentable {
    let shouldPlay: Bool

    final class Coordinator {
        let player = AVQueuePlayer()
        var looper: AVPlayerLooper?
        var isPlaying = false

        init() {
            player.isMuted = true
            player.automaticallyWaitsToMinimizeStalling = false
            guard let url = Bundle.main.url(forResource: "KomeCineMascot", withExtension: "mp4") else { return }
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }

        func setPlaying(_ shouldPlay: Bool) {
            guard isPlaying != shouldPlay else { return }
            isPlaying = shouldPlay
            if shouldPlay {
                player.play()
            } else {
                player.pause()
                player.seek(to: .zero)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> KomeCineMascotPlayerView {
        let view = KomeCineMascotPlayerView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        view.playerLayer.player = context.coordinator.player
        view.playerLayer.videoGravity = .resizeAspect
        context.coordinator.setPlaying(shouldPlay)
        return view
    }

    func updateUIView(_ view: KomeCineMascotPlayerView, context: Context) {
        context.coordinator.setPlaying(shouldPlay)
    }

    static func dismantleUIView(_ view: KomeCineMascotPlayerView, coordinator: Coordinator) {
        coordinator.player.pause()
        coordinator.player.removeAllItems()
        view.playerLayer.player = nil
    }
}

private struct KomeCineMascotTitle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = false

    private var shouldPlay: Bool {
        isVisible && scenePhase == .active && !reduceMotion
    }

    var body: some View {
        Group {
            if reduceMotion {
                KomeCineMascotSprite()
            } else {
                KomeCineMascotVideo(shouldPlay: shouldPlay)
            }
        }
        .frame(width: 124, height: 42)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("KomeCine")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home.mascot")
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
    }
}

private struct HomeView: View {
    @EnvironmentObject private var library: LocalLibrary
    @State private var latest:[Movie]=[]
    @State private var series:[Movie]=[]
    @State private var movies:[Movie]=[]
    @State private var animation:[Movie]=[]
    @State private var featured:[RankedMovie]=[]
    @State private var rankings:Rankings?
    @State private var rankingsUnavailable=false
    @State private var loading=true
    @State private var error:String?
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing:0) {
                    if !featured.isEmpty { FeaturedCarousel(items:featured,width:geometry.size.width) }
                    else if let first=latest.first { Hero(movie:first,width:geometry.size.width) }
                    else if loading { ProgressView().frame(height:300) }
                    else if let error { ContentUnavailableView { Label("Không tải được phim",systemImage:"wifi.exclamationmark") } description: { Text(error) } actions: { Button("Thử lại") { Task { await load() } } }.frame(height:300) }
                    MovieShelf(title:"Tiếp tục xem",subtitle:"Phim bạn đang theo dõi",movies:library.recent)
                    RankingShelf(title:"Top phim bộ hôm nay",items:rankings?.series ?? [])
                    RankingShelf(title:"Top phim lẻ hôm nay",items:rankings?.movies ?? [])
                    if rankingsUnavailable && rankings == nil {
                        HStack { Text("Chưa tải được bảng xếp hạng RoPhim.").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Thử lại") { Task { await loadRankings() } }.font(.caption.bold()) }.padding(.horizontal,20).padding(.top,20)
                    }
                    MovieShelf(title:"Mới cập nhật",subtitle:"Những câu chuyện vừa lên sóng",movies:latest)
                    MovieShelf(title:"Phim bộ",subtitle:"Cuốn hút qua từng tập",movies:series)
                    MovieShelf(title:"Phim lẻ",subtitle:"Chọn một bộ phim cho hôm nay",movies:movies)
                    MovieShelf(title:"Hoạt hình",subtitle:"Khám phá thế giới mới",movies:animation)
                }.frame(width:geometry.size.width).padding(.bottom,30)
            }.refreshable { await load() }
        }.background(Design.background.ignoresSafeArea())
            .navigationTitle("KomeCine").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.principal) { KomeCineMascotTitle() } }
            .task { if latest.isEmpty { await load() } }
    }
    private func load() async {
        #if DEBUG
        if ProcessInfo.processInfo.environment["KOMECINE_LIBRARY_PREVIEW"] == "1" { loading=false; return }
        #endif
        loading=true; error=nil
        async let rankingLoad: Void = loadRankings()
        async let featuredLoad = try? APIClient.shared.featured()
        do { latest=try await APIClient.shared.latest() } catch { self.error=error.localizedDescription }
        async let a = try? APIClient.shared.browse("phim-bo")
        async let b = try? APIClient.shared.browse("phim-le")
        async let c = try? APIClient.shared.browse("hoat-hinh")
        series = await a ?? []; movies = await b ?? []; animation = await c ?? []
        if let newFeatured = await featuredLoad, !newFeatured.isEmpty { featured=newFeatured }
        _ = await rankingLoad
        library.updatePosterFallbacks(from: featured.map(\.movie) + (rankings?.series ?? []).map(\.movie) + (rankings?.movies ?? []).map(\.movie))
        loading=false
    }
    private func loadRankings() async {
        do { rankings = try await APIClient.shared.rankings(); rankingsUnavailable=false }
        catch { rankingsUnavailable=true }
    }
}

private struct SearchView: View {
    @State private var query=""
    @State private var results:[Movie]=[]
    @State private var kind="phim-moi"
    @State private var category=""
    @State private var country=""
    @State private var year=""
    @State private var filters=Filters(categories:[],countries:[])
    @State private var page=1
    @State private var loading=false
    @State private var searchGeneration=UUID()
    @State private var error:String?
    private let columns=[GridItem(.adaptive(minimum:115),spacing:12)]
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Tìm câu chuyện\nbạn yêu thích.").font(.system(size:28,weight:.bold)).padding(.top,12)
                ScrollView(.horizontal,showsIndicators:false) { HStack(spacing:8) {
                    filterMenu("Loại phim",selection:$kind,options:[FilterItem(name:"Tất cả",slug:"phim-moi"),FilterItem(name:"Phim bộ",slug:"phim-bo"),FilterItem(name:"Phim lẻ",slug:"phim-le"),FilterItem(name:"Hoạt hình",slug:"hoat-hinh")])
                    filterMenu("Thể loại",selection:$category,options:[FilterItem(name:"Tất cả",slug:"")]+filters.categories)
                    filterMenu("Quốc gia",selection:$country,options:[FilterItem(name:"Tất cả",slug:"")]+filters.countries)
                    filterMenu("Năm",selection:$year,options:[FilterItem(name:"Tất cả",slug:"")]+(2000...Calendar.current.component(.year,from:Date())).reversed().map{FilterItem(name:String($0),slug:String($0))})
                }}
                if loading && results.isEmpty { ProgressView().frame(maxWidth:.infinity,minHeight:180) }
                else if let error { ContentUnavailableView("Không thể tải phim",systemImage:"wifi.exclamationmark",description:Text(error)) }
                else if results.isEmpty { ContentUnavailableView("Chưa có kết quả",systemImage:"magnifyingglass",description:Text("Thử một từ khóa hoặc bộ lọc khác.")) }
                LazyVGrid(columns:columns,alignment:.leading,spacing:20) { ForEach(results) { MovieCard(movie:$0,loadsPosterWhenVisible:true) } }
                if !results.isEmpty { Button("Xem thêm") { let generation=searchGeneration; Task { await loadMore(generation:generation) } }.frame(maxWidth:.infinity).padding().disabled(loading) }
            }.padding(.horizontal,20).padding(.bottom,30)
        }.background(Design.background.ignoresSafeArea()).navigationTitle("Khám phá").navigationBarTitleDisplayMode(.inline)
            .searchable(text:$query,prompt:"Tìm phim, diễn viên...")
            .task { filters = (try? await APIClient.shared.filters()) ?? filters }
            .task(id:"\(query)|\(kind)|\(category)|\(country)|\(year)") { let generation=UUID(); searchGeneration=generation; loading=false; page=1; results=[]; try? await Task.sleep(for:.milliseconds(350)); guard !Task.isCancelled, generation == searchGeneration else{return}; await loadMore(generation:generation) }
    }
    private func filterMenu(_ title:String,selection:Binding<String>,options:[FilterItem])->some View {
        Menu { Picker(title,selection:selection) { ForEach(options) { Text($0.name).tag($0.slug) } } } label: { HStack(spacing:5) { Text(options.first(where:{$0.slug==selection.wrappedValue && !$0.slug.isEmpty})?.name ?? title); Image(systemName:"chevron.down").font(.caption2) }.font(.caption.bold()).padding(.horizontal,12).padding(.vertical,9).background(Design.surface,in:Capsule()) }
    }
    private func loadMore(generation:UUID) async {
        guard !loading, generation == searchGeneration else{return}
        loading=true; error=nil
        let requestPage=page, requestQuery=query, requestKind=kind, requestCategory=category, requestCountry=country, requestYear=year
        defer { if generation == searchGeneration {loading=false} }
        do {
            let next = requestQuery.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? try await APIClient.shared.browse(requestKind,page:requestPage,category:requestCategory,country:requestCountry,year:requestYear) : try await APIClient.shared.search(requestQuery,page:requestPage,category:requestCategory,country:requestCountry,year:requestYear)
            guard !Task.isCancelled, generation == searchGeneration else{return}
            results += next.filter { movie in !results.contains(where:{$0.id==movie.id}) }; page=requestPage+1
        } catch { if !Task.isCancelled && generation == searchGeneration { self.error=error.localizedDescription } }
    }
}

private struct LibraryView: View {
    @EnvironmentObject private var library:LocalLibrary
    @EnvironmentObject private var auth:AuthManager
    @EnvironmentObject private var sync:CloudSync
    var body: some View {
        ScrollView { VStack(alignment:.leading,spacing:0) {
            Text("Thư viện của bạn").font(.largeTitle.bold()).padding(.horizontal,20).padding(.top,12)
            Text("Mọi câu chuyện bạn muốn giữ lại.").font(.subheadline).foregroundStyle(.secondary).padding(.horizontal,20).padding(.top,5)
            NavigationLink { DownloadsView() } label: { Label("Tải xuống", systemImage:"arrow.down.circle").font(.headline).frame(maxWidth:.infinity, alignment:.leading).padding(18).background(Design.surface, in:RoundedRectangle(cornerRadius:14)) }.padding(20)
            MovieShelf(title:"Tiếp tục xem",subtitle:"Quay lại nơi bạn dừng",movies:library.recent)
            MovieShelf(title:"Yêu thích",subtitle:"Danh sách dành riêng cho bạn",movies:library.favorites)
            if library.recent.isEmpty && library.favorites.isEmpty { ContentUnavailableView("Thư viện còn trống",systemImage:"heart",description:Text("Lưu phim yêu thích hoặc bắt đầu xem để tìm lại tại đây.")) }
            VStack(alignment:.leading,spacing:8) { Text("Tài khoản").font(.headline); if let name = auth.displayName { Text(name).font(.subheadline); Button("Đăng xuất") { Task { await auth.signOut() } } } else { Text("Đăng nhập để sử dụng tài khoản của bạn.").font(.subheadline).foregroundStyle(.secondary); Button("Đăng nhập bằng Google") { Task { await auth.signIn() } }.disabled(auth.busy) }; if let message=auth.message ?? sync.error { Text(message).font(.caption).foregroundStyle(.secondary) } else if sync.isSyncing { Text("Đang đồng bộ…").font(.caption).foregroundStyle(.secondary) } }.frame(maxWidth:.infinity,alignment:.leading).padding(18).background(Design.surface,in:RoundedRectangle(cornerRadius:14)).padding(20)
        }}.background(Design.background.ignoresSafeArea()).navigationTitle("Thư viện").navigationBarTitleDisplayMode(.inline)
    }
}

private struct MovieDetailView: View {
    let movie: Movie
    @EnvironmentObject private var library:LocalLibrary
    @EnvironmentObject private var playback:PlaybackCoordinator
    @State private var detail:MovieDetail?
    @State private var error:String?
    init(movie: Movie, initialDetail: MovieDetail? = nil) { self.movie=movie; _detail=State(initialValue:initialDetail) }
    var body: some View {
        GeometryReader { geometry in
        ScrollView { VStack(alignment:.leading,spacing:15) {
            ZStack(alignment:.bottom) { Poster(url:movie.backdropURL, fallbackURL:movie.posterURL).frame(width:geometry.size.width,height:260).clipped(); LinearGradient(colors:[.clear,Design.background],startPoint:.center,endPoint:.bottom) }.frame(width:geometry.size.width,height:260)
            VStack(alignment:.leading,spacing:14) {
                Text(movie.name).font(.title.bold()); if !movie.originName.isEmpty { Text(movie.originName).foregroundStyle(.secondary) }
                if let detail {
                    Text(([detail.quality,detail.language,detail.duration]+detail.categories).filter{!$0.isEmpty}.joined(separator:"  ·  ")).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button { if let source=library.resumeSource(in:detail) {playback.open(movie:movie,source:source,sources:detail.sources,description:detail.description)} } label: { Label(library.progress[movie.id] == nil ? "Xem ngay" : "Tiếp tục xem",systemImage:"play.fill").font(.headline).frame(maxWidth:.infinity).padding(13).background(Design.accent,in:RoundedRectangle(cornerRadius:10)).foregroundStyle(.black) }.disabled(detail.sources.isEmpty)
                        Button { library.toggleFavorite(movie) } label: { Image(systemName:library.favorites.contains(where:{$0.id==movie.id}) ? "heart.fill" : "heart").font(.title3).frame(width:48,height:48).background(Design.surface,in:RoundedRectangle(cornerRadius:10)) }
                    }
                    if !detail.description.isEmpty { Text(detail.description.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)).font(.subheadline).foregroundStyle(.secondary).lineSpacing(4) }
                    Text("Tập phim").font(.title3.bold()).padding(.top,8)
                    if detail.sources.isEmpty { Text("Phim này hiện chưa có nguồn phát.").foregroundStyle(.secondary) }
                    ForEach(Array(Set(detail.sources.map(\.server))).sorted(),id:\.self) { server in
                        Text(server).font(.subheadline.bold()).foregroundStyle(Design.accent)
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:76))],spacing:8) {
                            ForEach(detail.sources.filter{$0.server==server}) { source in Button(source.name.isEmpty ? source.slug : source.name) { playback.open(movie:movie,source:source,sources:detail.sources,description:detail.description) }.font(.caption.bold()).frame(maxWidth:.infinity,minHeight:42).background(Design.surface,in:RoundedRectangle(cornerRadius:8)) }
                        }
                    }
                } else if let error { Text(error).foregroundStyle(.secondary); Button("Thử lại") { Task { await load() } } }
                else { ProgressView().frame(maxWidth:.infinity,minHeight:100) }
            }.padding(.horizontal,20)
        }.frame(width:geometry.size.width).padding(.bottom,35)}
        }.background(Design.background.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
            .task { if detail == nil { await load() } }
    }
    private func load() async { error=nil; do { detail=try await APIClient.shared.detail(movie.slug) } catch { self.error=error.localizedDescription } }
}
