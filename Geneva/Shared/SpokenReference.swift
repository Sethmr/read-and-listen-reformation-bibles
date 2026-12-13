import GenevaCore

extension AppModel {
    /// A verse as it is said aloud: "Psalm 23, verse 4". Where VoiceOver, CarPlay or Siri read a
    /// place, the printed "Psalm 23:4" can come out as a time of day ("twenty-three oh four").
    func spoken(_ ref: VerseRef) -> String {
        String(localized: "\(format(ref.chapterRef)), verse \(ref.verse)")
    }
}
