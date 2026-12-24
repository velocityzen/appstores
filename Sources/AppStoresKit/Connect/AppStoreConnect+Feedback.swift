import FP
import Foundation

extension AppStoreConnect {
    /// The reviews customers wrote since `date`, newest first.
    public func reviews(
        of app: StoreApp,
        since date: Date
    ) async -> Result<[Review], StoreError> {
        await client.all(
            "v1/apps/\(app.id)/customerReviews",
            [
                "fields[customerReviews]":
                    "rating,title,body,reviewerNickname,createdDate,territory",
                "sort": "-createdDate",
                "limit": "200",
            ],
            read: { (document: Document<[Resource<ReviewAttributes>]>) in
                document.data.map(Review.init)
            },
            until: { page in page.contains { $0.createdAt < date } }
        )
        .map { reviews in reviews.filter { $0.createdAt >= date } }
    }

    /// The crashes TestFlight testers sent since `date`, newest first, with the version each
    /// one's build is of when it is among `builds`.
    ///
    /// The tester's email address, which Apple can send too, is not asked for.
    public func testFlightCrashes(
        of app: StoreApp,
        since date: Date,
        builds: [Build] = []
    ) async -> Result<[TestFlightCrash], StoreError> {
        let titles = Dictionary(builds.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        return await client.all(
            "v1/apps/\(app.id)/betaFeedbackCrashSubmissions",
            [
                "fields[betaFeedbackCrashSubmissions]":
                    "createdDate,comment,deviceModel,osVersion,devicePlatform,appUptimeInMilliseconds,build",
                "fields[builds]": "version",
                "include": "build",
                "sort": "-createdDate",
                "limit": "200",
            ],
            read: { (document: Document<[Resource<CrashAttributes>]>) in
                let numbers = document.included("builds").compactMapValues(\.version)
                return document.data.map { crash in
                    TestFlightCrash(
                        crash,
                        build: crash.related("build")
                            .flatMap { id in titles[id] ?? numbers[id].map { "(\($0))" } }
                    )
                }
            },
            until: { page in page.contains { $0.createdAt < date } }
        )
        .map { crashes in crashes.filter { $0.createdAt >= date } }
    }

    /// The crash log that came with a TestFlight crash.
    public func crashLog(of crashID: String) async -> Result<String, StoreError> {
        await client.document(
            "v1/betaFeedbackCrashSubmissions/\(crashID)/crashLog",
            as: Resource<CrashLogAttributes>.self
        )
        .flatMap {
            .fromOptional(
                $0.data.attributes.logText,
                error: .notFound("crash \(crashID) came without a log")
            )
        }
    }
}

struct ReviewAttributes: Decodable {
    let rating: Int
    let title: String?
    let body: String?
    let reviewerNickname: String?
    let territory: String?
    let createdDate: Date
}

struct CrashAttributes: Decodable {
    let createdDate: Date
    let comment: String?
    let deviceModel: String?
    let osVersion: String?
    let devicePlatform: Platform?
    let appUptimeInMilliseconds: Int64?
}

struct CrashLogAttributes: Decodable {
    let logText: String?
}

extension Review {
    init(_ resource: Resource<ReviewAttributes>) {
        let review = resource.attributes
        self.init(
            id: resource.id,
            rating: review.rating,
            title: review.title,
            body: review.body,
            nickname: review.reviewerNickname,
            territory: review.territory,
            createdAt: review.createdDate
        )
    }
}

extension TestFlightCrash {
    init(_ resource: Resource<CrashAttributes>, build: String?) {
        let crash = resource.attributes
        self.init(
            id: resource.id,
            createdAt: crash.createdDate,
            comment: crash.comment?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty,
            deviceModel: crash.deviceModel,
            osVersion: crash.osVersion,
            platform: crash.devicePlatform,
            uptime: crash.appUptimeInMilliseconds.map { Double($0) / 1000 },
            build: build
        )
    }
}
