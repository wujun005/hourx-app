package com.hourxportal.home

import android.content.Context
import com.google.android.gms.maps.model.LatLng
import com.google.android.libraries.places.api.Places
import com.google.android.libraries.places.api.model.AutocompleteSessionToken
import com.google.android.libraries.places.api.model.CircularBounds
import com.google.android.libraries.places.api.model.Place
import com.google.android.libraries.places.api.net.FetchPlaceRequest
import com.google.android.libraries.places.api.net.FindAutocompletePredictionsRequest
import com.google.android.libraries.places.api.net.PlacesClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class AddressPlaces(context: Context, apiKey: String?) {
    private val client: PlacesClient? by lazy {
        apiKey?.takeIf { it.isNotBlank() }?.let { key ->
            runCatching {
                Places.initializeWithNewPlacesApiEnabled(context, key)
                Places.createClient(context)
            }.getOrNull()
        }
    }
    private var sessionId: String? = null
    private var sessionToken: AutocompleteSessionToken? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "searchPlaces" -> search(call, result)
            "getPlace" -> getPlace(call, result)
            else -> result.notImplemented()
        }
    }

    private fun search(call: MethodCall, result: MethodChannel.Result) {
        val query = call.argument<String>("query")?.trim().orEmpty()
        val requestedSessionId = call.argument<String>("sessionToken").orEmpty()
        val latitude = call.argument<Number>("latitude")?.toDouble()
        val longitude = call.argument<Number>("longitude")?.toDouble()
        if (query.isEmpty() || query.length > 240 || requestedSessionId.isBlank() ||
            latitude == null || latitude !in -90.0..90.0 ||
            longitude == null || longitude !in -180.0..180.0
        ) {
            result.error("invalid_places_arguments", "Invalid address search.", null)
            return
        }
        val places = client
        if (places == null) {
            unavailable(result)
            return
        }
        if (sessionId != requestedSessionId) {
            sessionId = requestedSessionId
            sessionToken = AutocompleteSessionToken.newInstance()
        }
        val request = FindAutocompletePredictionsRequest.builder()
            .setQuery(query)
            .setCountries("AE")
            .setRegionCode("AE")
            .setLocationBias(CircularBounds.newInstance(LatLng(latitude, longitude), 50_000.0))
            .setSessionToken(sessionToken)
            .build()
        places.findAutocompletePredictions(request)
            .addOnSuccessListener { response ->
                result.success(response.autocompletePredictions.map { prediction ->
                    mapOf(
                        "id" to prediction.placeId,
                        "title" to prediction.getPrimaryText(null).toString(),
                        "subtitle" to prediction.getSecondaryText(null).toString(),
                    )
                })
            }
            .addOnFailureListener { unavailable(result) }
    }

    private fun getPlace(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id").orEmpty()
        val requestedSessionId = call.argument<String>("sessionToken").orEmpty()
        val token = sessionToken
        if (id.isBlank() || requestedSessionId != sessionId || token == null) {
            result.error("invalid_places_arguments", "Invalid address selection.", null)
            return
        }
        val places = client
        if (places == null) {
            unavailable(result)
            return
        }
        sessionId = null
        sessionToken = null
        val fields = listOf(
            Place.Field.LOCATION,
            Place.Field.FORMATTED_ADDRESS,
            Place.Field.ADDRESS_COMPONENTS,
        )
        val request = FetchPlaceRequest.builder(id, fields).setSessionToken(token).build()
        places.fetchPlace(request)
            .addOnSuccessListener { response ->
                val place = response.place
                val location = place.location
                if (location == null) {
                    unavailable(result)
                    return@addOnSuccessListener
                }
                result.success(mapOf(
                    "latitude" to location.latitude,
                    "longitude" to location.longitude,
                    "formattedAddress" to place.formattedAddress.orEmpty(),
                    "addressComponents" to place.addressComponents?.asList().orEmpty().map { component ->
                        mapOf("text" to component.name, "types" to component.types)
                    },
                ))
            }
            .addOnFailureListener { unavailable(result) }
    }

    private fun unavailable(result: MethodChannel.Result) {
        result.error("places_unavailable", "Address search is temporarily unavailable.", null)
    }
}
