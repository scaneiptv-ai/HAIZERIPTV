import Foundation

// MARK: - Boutons physiques de la télécommande Apple

enum RemoteButton: String, Codable, CaseIterable, Identifiable {
    case up
    case down
    case left
    case right
    case select
    case selectLong
    case menu
    case menuLong
    case playPause
    case nextTrack
    case previousTrack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .up: return "Flèche haut"
        case .down: return "Flèche bas"
        case .left: return "Flèche gauche"
        case .right: return "Flèche droite"
        case .select: return "Clic central"
        case .selectLong: return "Clic central maintenu"
        case .menu: return "Menu"
        case .menuLong: return "Menu maintenu"
        case .playPause: return "Lecture / Pause"
        case .nextTrack: return "Piste suivante"
        case .previousTrack: return "Piste précédente"
        }
    }

    var symbol: String {
        switch self {
        case .up: return "chevron.up"
        case .down: return "chevron.down"
        case .left: return "chevron.left"
        case .right: return "chevron.right"
        case .select: return "circle.circle"
        case .selectLong: return "circle.circle.fill"
        case .menu: return "menubar.rectangle"
        case .menuLong: return "menubar.arrow.up.rectangle"
        case .playPause: return "playpause"
        case .nextTrack: return "forward.end"
        case .previousTrack: return "backward.end"
        }
    }

    static let allButtons: [RemoteButton] = [
        .up, .down, .left, .right, .select, .selectLong,
        .menu, .menuLong, .playPause, .nextTrack, .previousTrack
    ]

    static let defaultMapping: [String: RemoteAction] = [
        RemoteButton.up.rawValue: .channelUp,
        RemoteButton.down.rawValue: .channelDown,
        RemoteButton.left.rawValue: .seekBackward,
        RemoteButton.right.rawValue: .seekForward,
        RemoteButton.select.rawValue: .toggleOSD,
        RemoteButton.selectLong.rawValue: .openZapping,
        RemoteButton.menu.rawValue: .back,
        RemoteButton.menuLong.rawValue: .openSettings,
        RemoteButton.playPause.rawValue: .togglePlayPause,
        RemoteButton.nextTrack.rawValue: .channelUp,
        RemoteButton.previousTrack.rawValue: .channelDown
    ]
}

// MARK: - Actions disponibles

enum RemoteAction: String, Codable, CaseIterable, Identifiable {
    case none
    case channelUp
    case channelDown
    case seekForward
    case seekBackward
    case volumeUp
    case volumeDown
    case togglePlayPause
    case toggleMute
    case openZapping
    case openGuide
    case openFavorites
    case openSearch
    case openSources
    case openSettings
    case openRemote
    case showInfo
    case toggleOSD
    case reload
    case back
    case openKeypad
    case lastChannel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Aucune action"
        case .channelUp: return "Chaîne suivante"
        case .channelDown: return "Chaîne précédente"
        case .seekForward: return "Avance de 30 s"
        case .seekBackward: return "Recule de 30 s"
        case .volumeUp: return "Volume +"
        case .volumeDown: return "Volume −"
        case .togglePlayPause: return "Lecture / Pause"
        case .toggleMute: return "Couper le son"
        case .openZapping: return "Ouvrir le zapping"
        case .openGuide: return "Ouvrir le guide / groupes"
        case .openFavorites: return "Ouvrir les favoris"
        case .openSearch: return "Ouvrir la recherche"
        case .openSources: return "Ouvrir les sources"
        case .openSettings: return "Ouvrir les réglages"
        case .openRemote: return "Ouvrir la télécommande"
        case .showInfo: return "Afficher les infos du flux"
        case .toggleOSD: return "Afficher / masquer l'OSD"
        case .reload: return "Recharger le flux"
        case .back: return "Retour"
        case .openKeypad: return "Pavé numérique"
        case .lastChannel: return "Dernière chaîne"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "nosign"
        case .channelUp: return "arrow.up.circle"
        case .channelDown: return "arrow.down.circle"
        case .seekForward: return "goforward.30"
        case .seekBackward: return "gobackward.30"
        case .volumeUp: return "speaker.plus"
        case .volumeDown: return "speaker.minus"
        case .togglePlayPause: return "playpause"
        case .toggleMute: return "speaker.slash"
        case .openZapping: return "square.grid.3x3"
        case .openGuide: return "list.bullet.rectangle"
        case .openFavorites: return "star"
        case .openSearch: return "magnifyingglass"
        case .openSources: return "externaldrive.connected.to.line.below"
        case .openSettings: return "gearshape"
        case .openRemote: return "appletvremote.gen4"
        case .showInfo: return "info.circle"
        case .toggleOSD: return "rectangle.on.rectangle"
        case .reload: return "arrow.clockwise"
        case .back: return "chevron.backward.circle"
        case .openKeypad: return "square.grid.3x3.topleft.filled"
        case .lastChannel: return "arrow.uturn.backward.circle"
        }
    }

    /// Actions qui n'ont de sens que pendant la lecture.
    var isPlayerOnly: Bool {
        switch self {
        case .channelUp, .channelDown, .seekForward, .seekBackward,
             .togglePlayPause, .toggleMute, .toggleOSD, .showInfo, .reload, .volumeUp, .volumeDown:
            return true
        default:
            return false
        }
    }
}
