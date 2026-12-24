import CoreLocation
import Flutter
import GooglePlaces

final class GooglePlacesBridge {
  private var client: GMSPlacesClient?
  private var sessions: [String: (token: GMSAutocompleteSessionToken, lastSearch: TimeInterval)] =
    [:]

  func configure(apiKey: String) {
    if GMSPlacesClient.provideAPIKey(apiKey) {
      client = GMSPlacesClient.shared()
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "searchPlaces" || call.method == "getPlace" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let client else {
      result(FlutterError(code: "PLACES_UNAVAILABLE", message: nil, details: nil))
      return
    }
    guard let arguments = call.arguments as? [String: Any],
      let sessionID = arguments["sessionToken"] as? String, !sessionID.isEmpty
    else {
      result(Self.invalidArguments)
      return
    }
    if call.method == "searchPlaces" {
      search(arguments, sessionID: sessionID, client: client, result: result)
    } else {
      details(arguments, sessionID: sessionID, client: client, result: result)
    }
  }

  private func search(
    _ arguments: [String: Any], sessionID: String, client: GMSPlacesClient,
    result: @escaping FlutterResult
  ) {
    guard
      let query = (arguments["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !query.isEmpty, let latitude = arguments["latitude"] as? Double,
      let longitude = arguments["longitude"] as? Double
    else {
      result(Self.invalidArguments)
      return
    }
    let center = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    guard CLLocationCoordinate2DIsValid(center) else {
      result(Self.invalidArguments)
      return
    }

    // Expire abandoned searches without affecting active autocomplete sessions.
    let now = ProcessInfo.processInfo.systemUptime
    sessions = sessions.filter { now - $0.value.lastSearch < 300 }
    let token = sessions[sessionID]?.token ?? GMSAutocompleteSessionToken()
    sessions[sessionID] = (token, now)

    let filter = GMSAutocompleteFilter()
    filter.countries = ["AE"]
    filter.locationBias = GMSPlaceCircularLocationOption(center, 50_000)
    let request = GMSAutocompleteRequest(query: query)
    request.filter = filter
    request.sessionToken = token
    client.fetchAutocompleteSuggestions(from: request) { suggestions, error in
      guard error == nil else {
        result(Self.requestFailed)
        return
      }
      let rows = (suggestions ?? []).compactMap { suggestion -> [String: String]? in
        guard let place = suggestion.placeSuggestion else { return nil }
        return [
          "id": place.placeID,
          "title": place.attributedPrimaryText.string,
          "subtitle": place.attributedSecondaryText?.string ?? "",
        ]
      }
      result(rows)
    }
  }

  private func details(
    _ arguments: [String: Any], sessionID: String, client: GMSPlacesClient,
    result: @escaping FlutterResult
  ) {
    guard let placeID = arguments["id"] as? String, !placeID.isEmpty else {
      result(Self.invalidArguments)
      return
    }
    let fields: [GMSPlaceProperty] = [.coordinate, .formattedAddress, .addressComponents]
    let request = GMSFetchPlaceRequest(
      placeID: placeID,
      placeProperties: fields.map(\.rawValue),
      sessionToken: sessions.removeValue(forKey: sessionID)?.token
    )
    client.fetchPlace(with: request) { place, error in
      guard error == nil, let place, CLLocationCoordinate2DIsValid(place.coordinate) else {
        result(Self.requestFailed)
        return
      }
      let components: [[String: Any]] = (place.addressComponents ?? []).map {
        ["text": $0.name, "types": $0.types]
      }
      result([
        "latitude": place.coordinate.latitude,
        "longitude": place.coordinate.longitude,
        "formattedAddress": place.formattedAddress ?? "",
        "addressComponents": components,
      ])
    }
  }

  private static let invalidArguments = FlutterError(
    code: "INVALID_ARGUMENTS", message: nil, details: nil
  )
  private static let requestFailed = FlutterError(
    code: "PLATFORM_ERROR", message: "Place lookup is temporarily unavailable.", details: nil
  )
}
