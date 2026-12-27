import Foundation

extension AnalyticsService {
    /// Fetches Pages Functions invocation volume and performance metrics
    func getPagesAnalytics(accountId: String, projectName: String, days: Int) async throws -> [WorkerAnalyticsItem] {
        // First try standard workersInvocationsAdaptive with scriptName
        let items = try? await getWorkerAnalytics(accountId: accountId, scriptName: projectName, days: days)
        if let items, !items.isEmpty {
            return items
        }

        // Fallback: Query pagesFunctionsInvocationsAdaptiveGroups with proper dimensions
        let pastDate: Date
        if days == 1 {
            pastDate = Calendar.current.date(byAdding: .hour, value: -24, to: Date()) ?? Date()
        } else {
            pastDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        }
        let startDateString = DateFormatters.formatISO8601(pastDate)
        let endDateString = DateFormatters.formatISO8601(Date())

        let dimension = (days == 1) ? "datetimeHour" : "date"
        let orderBy = (days == 1) ? "datetimeHour_ASC" : "date_ASC"

        let query = """
        query {
          viewer {
            accounts(filter: { accountTag: "\(GraphQLLiteral.escaped(accountId))" }) {
              pagesFunctionsInvocationsAdaptiveGroups(
                limit: 1000,
                filter: {
                  datetime_geq: "\(startDateString)",
                  datetime_leq: "\(endDateString)"
                },
                orderBy: [\(orderBy)]
              ) {
                dimensions {
                  \(dimension)
                  scriptName
                }
                sum {
                  requests
                  errors
                }
              }
            }
          }
        }
        """

        let payload: [String: Any] = ["query": query]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let request = try factory.createAuthenticatedRequest(path: "graphql", method: "POST", body: data)
        let rawData = try await client.performDataRequest(request)

        do {
            let decoded = try JSONDecoder().decode(GraphQLResponse<WorkerAnalyticsViewerData>.self, from: rawData)
            if let errors = decoded.errors, !errors.isEmpty, decoded.data == nil {
                throw APIError.cloudflareError(errors.first?.message ?? "GraphQL Query Failed")
            }
            let list = decoded.data?.viewer.accounts?.first?.pagesFunctionsInvocationsAdaptiveGroups ?? []
            return list.filter { $0.dimensions.scriptName == projectName }
        } catch let apiError as APIError {
            throw apiError
        } catch {
            throw APIError.decodingError(error.localizedDescription)
        }
    }
}
