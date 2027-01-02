import Foundation

// One controller per active slot. Publish changes only after the atomic write.
@MainActor
final class GrandPrixController {
  private let file: URL
  private(set) var campaign: GrandPrixCampaign

  #if os(iOS)
  static func current(vehicle: String) throws -> GrandPrixController {
    let base = try FileManager.default.url(for:.applicationSupportDirectory, in:.userDomainMask,
                                           appropriateFor:nil, create:true)
    return try Self(directory:base.appendingPathComponent(RRSlots.key("GrandPrix-v3")),vehicle:vehicle)
  }
  #endif

  init(directory: URL, vehicle: String) throws {
    let fm = FileManager.default
    try fm.createDirectory(at:directory,withIntermediateDirectories:true)
    #if os(iOS)
    var folder = directory
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    #endif
    file = directory.appendingPathComponent("campaign.json")
    if fm.fileExists(atPath:file.path) {
      campaign = try JSONDecoder().decode(GrandPrixCampaign.self,from:Data(contentsOf:file))
      try campaign.recover()
    } else {
      campaign = GrandPrixCampaign(vehicle:vehicle)
      try update { _ in }
    }
  }

  func update(_ change: (inout GrandPrixCampaign) throws -> Void) throws {
    var next = campaign
    try change(&next)
    try JSONEncoder().encode(next).write(to:file,options:[.atomic,.completeFileProtection])
    campaign = next
  }
}
