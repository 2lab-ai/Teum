import XCTest
@testable import TeumCore

final class NoteSyncPlanTests: XCTestCase {
    func testConcurrentEditsKeepBothBodiesAndAttachments() throws {
        let local = DayNote(text: "local", audioRecordingIds: [UUID()], mediaAttachmentIds: [UUID()])
        let remote = DayNote(id: local.id, text: "remote")
        let trash = DayNote(text: "trash", deletedAt: Date())
        let id = local.id
        let plan = try NoteSyncPlan.resolve(base: [id: "start"], local: [id: "local"], remote: [id: "remote"])
        let merge = try plan.merging(NoteBook(notes: [local, trash]), fetched: [id: remote])
        let copy = try XCTUnwrap(merge.notes.first { $0.text == "local" })
        XCTAssertNotEqual(copy.id, id)
        XCTAssertEqual(copy.mediaAttachmentIds, local.mediaAttachmentIds)
        XCTAssertEqual(copy.audioRecordingIds, local.audioRecordingIds)
        XCTAssertEqual(merge.uploads, [copy.id])
        XCTAssertTrue(merge.notes.contains(remote))
        XCTAssertTrue(merge.notes.contains(trash))
        let retry = try plan.merging(NoteBook(notes: [local, trash, copy]), fetched: [id: remote])
        XCTAssertEqual(retry.notes.count, 3)
    }

    func testRemoteDeletionIsSoftAndLocalDeletionRequiresBaseline() throws {
        let local = DayNote(text: "visible")
        let trash = DayNote(text: "local trash", deletedAt: Date())
        let remote = DayNote(text: "incoming")
        let plan = try NoteSyncPlan.resolve(
            base: [local.id: "a", trash.id: "b"], local: [local.id: "a"],
            remote: [trash.id: "b", remote.id: "c"]
        )
        let merge = try plan.merging(NoteBook(notes: [local, trash]), fetched: [remote.id: remote])
        XCTAssertEqual(merge.deletions, [trash.id])
        XCTAssertEqual(merge.notes.filter(\.isDeleted).count, 2)
        XCTAssertEqual(merge.notes.filter(\.isVisible), [remote])
        XCTAssertThrowsError(try plan.merging(NoteBook(notes: [local, trash]), fetched: [:]))
    }
}
