package dk.rpaasch.geogaet

import android.content.Context
import android.view.View
import com.google.android.gms.maps.StreetViewPanoramaOptions
import com.google.android.gms.maps.StreetViewPanoramaView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Opretter Street View-panoramaer til Flutter-widget'en StreetViewPanorama. */
class StreetViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        return StreetViewPlatformView(context, params?.get("panoId") as? String)
    }
}

class StreetViewPlatformView(context: Context, panoId: String?) : PlatformView {
    private val panorama: StreetViewPanoramaView

    init {
        val options = StreetViewPanoramaOptions()
            .streetNamesEnabled(false) // vejnavne ville afsløre svaret
            .userNavigationEnabled(true)
            .zoomGesturesEnabled(true)
            .panningGesturesEnabled(true)
        if (panoId != null) options.panoramaId(panoId)

        panorama = StreetViewPanoramaView(context, options)
        panorama.onCreate(null)
        panorama.onStart()
        panorama.onResume()
        panorama.getStreetViewPanoramaAsync { pano ->
            pano.isStreetNamesEnabled = false
        }
    }

    override fun getView(): View = panorama

    override fun dispose() {
        panorama.onPause()
        panorama.onStop()
        panorama.onDestroy()
    }
}
