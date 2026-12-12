import ThermalCore

struct NetworkSpeedTests {
    typealias Counters = NetworkSpeedSampler.Counters

    func testRates() {
        let sampler = NetworkSpeedSampler()
        let start: UInt64 = 1 << 40
        let wifi = Counters(received: start, sent: 1_000)
        let lan = Counters(received: 300, sent: 200)
        expectNil(sampler.record(["en0": wifi, "en1": lan], at: 0))
        let next = ["en0": Counters(received: start + 5_000, sent: 1_500),
                    "en1": Counters(received: 800, sent: 450)]
        expectEqual(sampler.record(next, at: 2.5), NetworkSpeed(download: 2_200, upload: 300))
        expectEqual(sampler.record(next, at: 7.5), NetworkSpeed(download: 0, upload: 0))
        // Interface removal and a new adapter with pre-existing traffic.
        let changed = ["en1": Counters(received: 900, sent: 450), "en7": wifi]
        expectEqual(sampler.record(changed, at: 9.5), NetworkSpeed(download: 50, upload: 0))
        expectNil(sampler.record(["en0": wifi], at: 11.5))
    }

    func testDiscontinuities() {
        let sampler = NetworkSpeedSampler()
        let first = ["en0": Counters(received: 1_000, sent: 200)]
        let reset = ["en0": Counters(received: 30, sent: 250)]
        expectNil(sampler.record(first, at: 0))
        expectNil(sampler.record(reset, at: 2))
        expectEqual(sampler.record(reset, at: 4), NetworkSpeed(download: 0, upload: 0))
        expectNil(sampler.record(nil, at: 5))
        expectNil(sampler.record(first, at: 6))
        expectNil(sampler.record(first, at: 6))
        expectNil(sampler.record(first, at: 5))
        expectNil(sampler.record(first, at: 30))
        expectNil(sampler.record([:], at: 32))
        expectNil(sampler.record(first, at: 34))
        sampler.reset()
        expectNil(sampler.record(first, at: 36))
    }
}
