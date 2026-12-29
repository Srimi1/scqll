package studio.flowframe.flowframe

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.PointF
import android.media.FaceDetector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "rollfold/portrait")
            .setMethodCallHandler { call, result ->
                val bytes = call.arguments as? ByteArray
                if (call.method != "face" || bytes == null) {
                    result.notImplemented()
                } else {
                    Thread {
                        val face = runCatching { locateFace(bytes) }.getOrNull()
                        runOnUiThread { result.success(face) }
                    }.start()
                }
            }
    }

    private fun locateFace(bytes: ByteArray): List<Double>? {
        val raw = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: return null
        val bitmap = raw.copy(Bitmap.Config.RGB_565, false) ?: return null
        raw.recycle()
        try {
            val faces = arrayOfNulls<FaceDetector.Face>(6)
            FaceDetector(bitmap.width, bitmap.height, faces.size).findFaces(bitmap, faces)
            val face = faces.filterNotNull().maxByOrNull { it.eyesDistance() } ?: return null
            val center = PointF()
            face.getMidPoint(center)
            val d = face.eyesDistance().toDouble()
            return listOf(
                (center.x + .56 * d) / bitmap.width,
                (center.y + .27 * d) / bitmap.height,
                .69 * d / minOf(bitmap.width, bitmap.height)
            )
        } finally {
            bitmap.recycle()
        }
    }
}
