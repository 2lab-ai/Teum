import TeumCore
@testable import TeumApple
import XCTest

final class EventPublisherTests: XCTestCase {
    func testEventPublishing() async throws {
        let publisher = InMemoryEventPublisher()

        var receivedEvents: [DomainEvent] = []
        let expectation = XCTestExpectation(description: "Event received")

        let subscriptionId = publisher.subscribe { event in
            receivedEvents.append(event)
            expectation.fulfill()
        }

        let note = DayNote(date: Date(), text: "Test note")
        await publisher.publish(.noteCreated(note))

        await fulfillment(of: [expectation], timeout: 1.0)

        XCTAssertEqual(receivedEvents.count, 1)
        if case let .noteCreated(receivedNote) = receivedEvents[0] {
            XCTAssertEqual(receivedNote.text, "Test note")
        } else {
            XCTFail("Wrong event type received")
        }

        publisher.unsubscribe(subscriptionId)
    }

    func testMultipleSubscribers() async throws {
        let publisher = InMemoryEventPublisher()

        var subscriber1Events: [DomainEvent] = []
        var subscriber2Events: [DomainEvent] = []

        let expectation1 = XCTestExpectation(description: "Subscriber 1 received")
        let expectation2 = XCTestExpectation(description: "Subscriber 2 received")

        let sub1 = publisher.subscribe { event in
            subscriber1Events.append(event)
            expectation1.fulfill()
        }

        let sub2 = publisher.subscribe { event in
            subscriber2Events.append(event)
            expectation2.fulfill()
        }

        let note = DayNote(date: Date(), text: "Test")
        await publisher.publish(.noteCreated(note))

        await fulfillment(of: [expectation1, expectation2], timeout: 1.0)

        XCTAssertEqual(subscriber1Events.count, 1)
        XCTAssertEqual(subscriber2Events.count, 1)

        publisher.unsubscribe(sub1)
        publisher.unsubscribe(sub2)
    }
}
