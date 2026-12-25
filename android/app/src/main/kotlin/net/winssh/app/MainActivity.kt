package net.winssh.app

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var easyTierVpnPlugin: EasyTierVpnPlugin? = null
    private var appUpdaterPlugin: AppUpdaterPlugin? = null
    private var biometricAuthPlugin: BiometricAuthPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        easyTierVpnPlugin = EasyTierVpnPlugin(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        appUpdaterPlugin = AppUpdaterPlugin(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        biometricAuthPlugin = BiometricAuthPlugin(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (easyTierVpnPlugin?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
        if (appUpdaterPlugin?.onActivityResult(requestCode, resultCode) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        easyTierVpnPlugin?.dispose()
        easyTierVpnPlugin = null
        appUpdaterPlugin?.dispose()
        appUpdaterPlugin = null
        biometricAuthPlugin?.dispose()
        biometricAuthPlugin = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
