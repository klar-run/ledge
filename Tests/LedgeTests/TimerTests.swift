import AppKit
import Testing
@testable import Ledge

@MainActor
@Suite struct TimerTests {
    private func makeTimer() -> (TimerService, () -> Int) {
        let timer = TimerService()
        var rings = 0
        timer.playAlarm = { rings += 1 }
        return (timer, { rings })
    }

    @Test func formatsMinutesAndSeconds() {
        #expect(TimerService.format(25 * 60) == "25:00")
        #expect(TimerService.format(61) == "1:01")
        #expect(TimerService.format(0.2) == "0:01")      // rounds up, so it never shows 0:00 while running
        #expect(TimerService.format(-3) == "0:00")
    }

    @Test func startsAndCountsDown() {
        let (timer, _) = makeTimer()
        timer.set(seconds: 10)
        timer.start()
        #expect(timer.isRunning)
        #expect(timer.isActive)
        timer.tick(now: Date().addingTimeInterval(3.5))
        #expect(timer.label == "0:07")
        #expect(timer.progress > 0.3 && timer.progress < 0.4)
        timer.reset()
    }

    /// Regression: the alarm was a local NSSound that could be released before it played,
    /// so the end of a session was often silent. Now finishing always rings, exactly once.
    @Test func finishingRingsTheAlarmOnceAndResets() {
        let (timer, rings) = makeTimer()
        var finished = 0
        timer.onFinish = { finished += 1 }
        timer.set(seconds: 5)
        timer.start()
        timer.tick(now: Date().addingTimeInterval(6))
        #expect(rings() == 1)
        #expect(finished == 1)
        #expect(!timer.isRunning)
        #expect(timer.justFinished)
        #expect(timer.remaining == timer.duration)     // ready for the next session
        timer.tick(now: Date().addingTimeInterval(20))  // a stray tick after the end does nothing
        #expect(rings() == 1)
    }

    @Test func pauseKeepsTheExactTimeLeft() {
        let (timer, _) = makeTimer()
        timer.set(seconds: 60)
        timer.start()
        timer.pause()
        #expect(!timer.isRunning)
        #expect(timer.isPaused)
        #expect(timer.remaining <= 60 && timer.remaining > 59.5)
        timer.start()
        #expect(timer.isRunning)
        timer.reset()
        #expect(timer.remaining == 60)
        #expect(!timer.isActive)
    }

    @Test func changingDurationStopsTheTimer() {
        let (timer, _) = makeTimer()
        timer.start()
        timer.set(minutes: 5)
        #expect(!timer.isRunning)
        #expect(timer.duration == 300)
        #expect(timer.label == "5:00")
    }

    @Test func alarmSoundExists() {
        // The chime is a system sound; if Apple ever renames it, the alarm would go silent.
        #expect(NSSound(named: "Glass") != nil)
    }
}
