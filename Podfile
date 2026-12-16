platform :tvos, '17.0'

# TVVLCKit = libVLC compilé pour tvOS par VideoLAN.
#
# AVFoundation ne décode que MP4/MOV, HLS et MPEG-TS : Matroska (.mkv), AVI,
# WMV ou FLV échouent quel que soit le réglage de l'application. libVLC
# embarque ses propres décodeurs et lit ces fichiers directement, sur la même
# Apple TV, sans conversion ni serveur intermédiaire.
target 'HAIZERIPTV' do
  use_frameworks!
  pod 'TVVLCKit', '~> 3.7'
end
