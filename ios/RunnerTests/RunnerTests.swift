import Foundation
import Testing

struct RunnerTests {
  @Test func declaresPhotoAccessForImportAndExport() {
    let configuration = Bundle.main.infoDictionary
    #expect(configuration?["NSPhotoLibraryUsageDescription"] is String)
    #expect(configuration?["NSPhotoLibraryAddUsageDescription"] is String)
  }
}
