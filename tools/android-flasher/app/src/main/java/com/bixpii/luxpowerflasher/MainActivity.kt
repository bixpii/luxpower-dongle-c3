package com.bixpii.luxpowerflasher

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.view.View
import android.widget.ArrayAdapter
import android.widget.EditText
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.Spinner
import android.widget.TextView
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import com.google.android.material.button.MaterialButton
import com.google.android.material.card.MaterialCardView
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.google.android.material.materialswitch.MaterialSwitch
import com.google.android.material.progressindicator.LinearProgressIndicator
import com.hoho.android.usbserial.driver.UsbSerialDriver
import com.hoho.android.usbserial.driver.UsbSerialPort
import com.hoho.android.usbserial.driver.UsbSerialProber
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : AppCompatActivity() {

    companion object {
        private const val ACTION_USB_PERMISSION = "com.bixpii.luxpowerflasher.USB_PERMISSION"
        private const val GITHUB_FW_URL =
            "https://raw.githubusercontent.com/bixpii/luxpower-dongle-c3/main/firmware/yan-lux-dongle-firmware.factory.bin"
    }

    private lateinit var usbManager: UsbManager
    private lateinit var tvBadge: TextView
    private lateinit var tvUsbPort: TextView
    private lateinit var btnRefresh: MaterialButton
    private lateinit var spinnerBaud: Spinner
    private lateinit var switchAutoBoot: MaterialSwitch
    private lateinit var rgSource: RadioGroup
    private lateinit var rbGithub: RadioButton
    private lateinit var rbLocal: RadioButton
    private lateinit var tvFwPath: TextView
    private lateinit var btnPickFw: MaterialButton
    private lateinit var btnBackup: MaterialButton
    private lateinit var btnFlash: MaterialButton
    private lateinit var btnRestore: MaterialButton
    private lateinit var progressBar: LinearProgressIndicator
    private lateinit var tvStatus: TextView
    private lateinit var tvLog: TextView
    private lateinit var logScroll: ScrollView
    private lateinit var cardSolution: MaterialCardView
    private lateinit var tvSolutionTitle: TextView
    private lateinit var tvSolutionBody: TextView

    private val worker = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val isBusy = AtomicBoolean(false)
    private val isProbing = AtomicBoolean(false)
    private val cancelOp = AtomicBoolean(false)

    private var currentDriver: UsbSerialDriver? = null
    private var localFwUri: Uri? = null
    private var bootDetected = false
    private var detectedDeviceId = -1

    private val filePicker = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            localFwUri = uri
            tvFwPath.text = uri.lastPathSegment ?: uri.toString()
            appendLog("Đã chọn file: ${tvFwPath.text}\n")
        }
    }

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                ACTION_USB_PERMISSION -> {
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    if (granted) {
                        appendLog("==> Đã cấp quyền USB OTG.\n")
                        scanUsbDevices(requestIfMissing = false)
                    } else {
                        setBadge("Chưa cấp quyền USB", Kind.ERROR)
                    }
                }
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                    bootDetected = false
                    scanUsbDevices(requestIfMissing = true)
                }
                UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                    bootDetected = false
                    currentDriver = null
                    tvUsbPort.text = "OTG: Đã rút cáp USB-TTL"
                    setBadge("Chưa cắm OTG", Kind.INFO)
                }
            }
        }
    }

    private val autoBootRunnable = object : Runnable {
        override fun run() {
            if (!isBusy.get() && switchAutoBoot.isChecked && !bootDetected) {
                probeBootModeOnce()
            }
            mainHandler.postDelayed(this, 2200)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)

        usbManager = getSystemService(Context.USB_SERVICE) as UsbManager
        bindViews()
        setupListeners()
        registerUsbReceiver()
        scanUsbDevices(requestIfMissing = true)
        mainHandler.postDelayed(autoBootRunnable, 1500)
    }

    override fun onDestroy() {
        super.onDestroy()
        cancelOp.set(true)
        mainHandler.removeCallbacks(autoBootRunnable)
        try {
            unregisterReceiver(usbReceiver)
        } catch (_: Exception) {
        }
    }

    private fun bindViews() {
        tvBadge = findViewById(R.id.tvBadge)
        tvUsbPort = findViewById(R.id.tvUsbPort)
        btnRefresh = findViewById(R.id.btnRefresh)
        spinnerBaud = findViewById(R.id.spinnerBaud)
        switchAutoBoot = findViewById(R.id.switchAutoBoot)
        rgSource = findViewById(R.id.rgSource)
        rbGithub = findViewById(R.id.rbGithub)
        rbLocal = findViewById(R.id.rbLocal)
        tvFwPath = findViewById(R.id.tvFwPath)
        btnPickFw = findViewById(R.id.btnPickFw)
        btnBackup = findViewById(R.id.btnBackup)
        btnFlash = findViewById(R.id.btnFlash)
        btnRestore = findViewById(R.id.btnRestore)
        progressBar = findViewById(R.id.progressBar)
        tvStatus = findViewById(R.id.tvStatus)
        tvLog = findViewById(R.id.tvLog)
        logScroll = findViewById(R.id.logScroll)
        cardSolution = findViewById(R.id.cardSolution)
        tvSolutionTitle = findViewById(R.id.tvSolutionTitle)
        tvSolutionBody = findViewById(R.id.tvSolutionBody)

        val bauds = listOf("115200", "230400", "460800")
        spinnerBaud.adapter = ArrayAdapter(this, android.R.layout.simple_spinner_dropdown_item, bauds)
        spinnerBaud.setSelection(0)
        appendLog("Sẵn sàng. Cắm USB-TTL qua cáp OTG vào Samsung để bắt đầu.\n")
    }

    private fun setupListeners() {
        btnRefresh.setOnClickListener {
            bootDetected = false
            scanUsbDevices(requestIfMissing = true)
        }

        rgSource.setOnCheckedChangeListener { _, checkedId ->
            val isLocal = checkedId == R.id.rbLocal
            btnPickFw.isEnabled = isLocal && !isBusy.get()
            tvFwPath.text = if (isLocal) {
                localFwUri?.lastPathSegment ?: "Chưa chọn file .factory.bin..."
            } else {
                "firmware/yan-lux-dongle-firmware.factory.bin"
            }
        }

        btnPickFw.setOnClickListener {
            filePicker.launch(arrayOf("application/octet-stream", "*/*"))
        }

        findViewById<View>(R.id.btnClearLog).setOnClickListener {
            tvLog.text = ""
        }

        btnBackup.setOnClickListener { onBackupClicked() }
        btnFlash.setOnClickListener { onFlashClicked() }
        btnRestore.setOnClickListener { onRestoreClicked() }
    }

    private fun registerUsbReceiver() {
        val filter = IntentFilter().apply {
            addAction(ACTION_USB_PERMISSION)
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(usbReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(usbReceiver, filter)
        }
    }

    private fun scanUsbDevices(requestIfMissing: Boolean) {
        val drivers = UsbSerialProber.getDefaultProber().findAllDrivers(usbManager)
        if (drivers.isEmpty()) {
            currentDriver = null
            tvUsbPort.text = "OTG: Chưa thấy USB-TTL"
            if (!isBusy.get()) setBadge("Chưa cắm OTG", Kind.INFO)
            return
        }
        val drv = drivers.first()
        currentDriver = drv
        val dev = drv.device
        val name = dev.productName ?: "USB-TTL (${dev.vendorId}:${dev.productId})"
        tvUsbPort.text = "OTG: $name"

        if (!usbManager.hasPermission(dev)) {
            if (requestIfMissing) {
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val permIntent = Intent(ACTION_USB_PERMISSION).setPackage(packageName)
                val pi = PendingIntent.getBroadcast(this, 0, permIntent, flags)
                usbManager.requestPermission(dev, pi)
            }
            return
        }

        if (detectedDeviceId != dev.deviceId) {
            bootDetected = false
            detectedDeviceId = dev.deviceId
            appendLog("==> Đã nhận cổng OTG: $name\n")
        }
    }

    private fun openSerialPort(baud: Int): UsbSerialPort? {
        val drv = currentDriver ?: UsbSerialProber.getDefaultProber().findAllDrivers(usbManager).firstOrNull()
            ?: return null
        if (!usbManager.hasPermission(drv.device)) return null
        val conn = usbManager.openDevice(drv.device) ?: return null
        val port = drv.ports[0]
        port.open(conn)
        port.setParameters(baud, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
        return port
    }

    private fun probeBootModeOnce() {
        val drv = currentDriver ?: return
        if (!usbManager.hasPermission(drv.device)) return
        if (!isProbing.compareAndSet(false, true)) return

        worker.execute {
            try {
                if (isBusy.get()) return@execute
                val port = openSerialPort(115200) ?: return@execute
                try {
                    val bl = Esp32C3Bootloader(port)
                    if (bl.sync(attempts = 1)) {
                        val mac = bl.readMacFull()
                        bootDetected = true
                        runOnUiThread {
                            setBadge("ESP32-C3 • $mac", Kind.SUCCESS)
                            setSolution(
                                Kind.SUCCESS,
                                "Đã tự động nhận Boot Mode (ESP32-C3)",
                                "• MAC: $mac\n• Sẵn sàng Backup Gốc, Nạp Firmware hoặc Khôi phục."
                            )
                            appendLog("==> [Tự động] Boot Mode ESP32-C3 • MAC: $mac\n")
                        }
                    }
                } finally {
                    try { port.close() } catch (_: Exception) {}
                }
            } catch (_: Exception) {
            } finally {
                isProbing.set(false)
            }
        }
    }

    private fun selectedBaud(): Int = (spinnerBaud.selectedItem?.toString() ?: "115200").toIntOrNull() ?: 115200

    private fun onBackupClicked() {
        if (!ensureUsbReady()) return
        val input = EditText(this).apply {
            hint = "Ví dụ: JE82C (có thể bỏ trống)"
            setSingleLine()
        }
        MaterialAlertDialogBuilder(this)
            .setTitle("Backup Firmware Gốc (4 MB)")
            .setMessage("SN sẽ tự động đọc từ chip.\nNhập thêm mã PIN trên tem vỏ (nếu muốn):")
            .setView(input)
            .setPositiveButton("Bắt đầu Backup") { _, _ ->
                val pin = input.text.toString().trim().replace(" ", "").uppercase()
                runTask("Đang Backup 4 MB...") {
                    val port = openSerialPort(115200) ?: throw Exception("Không mở được cổng OTG")
                    try {
                        val bl = Esp32C3Bootloader(port)
                        if (!bl.sync(4)) throw Exception("No serial data received: Chưa vào Boot Mode")
                        val mac = bl.readMacFull()
                        val mac6 = mac.replace(":", "").takeLast(6).uppercase()
                        bl.attachSpiFlash()
                        val baud = selectedBaud()
                        if (baud != 115200) {
                            appendLog("Chuyển tốc độ sang $baud...\n")
                            bl.changeBaud(baud, 115200)
                        }
                        appendLog("Đang đọc 4 MB Flash (tốc độ $baud)...\n")
                        val data = bl.readFlash(0, 0x400000, cancelOp) { pct ->
                            updateProgress(pct, "Backup $pct%")
                        }
                        val sn = extractSnFromFlash(data)
                        val idPart = if (sn.isNotEmpty()) sn else "DONGLE"
                        val filename = if (pin.isNotEmpty()) {
                            "$idPart-$pin-stock-backup-$mac6.bin"
                        } else {
                            "$idPart-stock-backup-$mac6.bin"
                        }
                        saveToDownloadsLuxpower(filename, data)
                        appendLog("==> ĐÃ LƯU: Downloads/LUXPOWER/$filename\n")
                        runOnUiThread {
                            setBadge("Backup xong", Kind.SUCCESS)
                            setSolution(
                                Kind.SUCCESS,
                                "Backup thành công 4 MB!",
                                "• SN đọc được: ${if (sn.isNotEmpty()) sn else "Không có NVS gốc"}\n• File: Downloads/LUXPOWER/$filename"
                            )
                        }
                    } finally {
                        try { port.close() } catch (_: Exception) {}
                    }
                }
            }
            .setNegativeButton("Hủy", null)
            .show()
    }

    private fun onFlashClicked() {
        if (!ensureUsbReady()) return
        val fromGithub = rbGithub.isChecked
        if (!fromGithub && localFwUri == null) {
            setBadge("Chưa chọn .bin", Kind.ERROR)
            setSolution(Kind.ERROR, "Chưa chọn file Firmware", "Bấm \"Chọn .bin\" hoặc chuyển sang \"GitHub (mới nhất)\".")
            return
        }

        runTask("Đang Nạp Firmware...") {
            val fwBytes = if (fromGithub) {
                appendLog("==> Đang tải firmware từ GitHub...\n")
                updateProgress(10, "Tải GitHub...")
                downloadGithubFirmware()
            } else {
                contentResolver.openInputStream(localFwUri!!)?.use { it.readBytes() }
                    ?: throw Exception("Không đọc được file .bin đã chọn")
            }
            appendLog("Kích thước firmware: ${fwBytes.size} bytes\n")

            val port = openSerialPort(115200) ?: throw Exception("Không mở được cổng OTG")
            try {
                val bl = Esp32C3Bootloader(port)
                if (!bl.sync(4)) throw Exception("No serial data received: Chưa vào Boot Mode")
                val mac = bl.readMacFull()
                appendLog("Chip MAC: $mac\n")
                bl.attachSpiFlash()
                val baud = selectedBaud()
                if (baud != 115200) {
                    appendLog("Chuyển tốc độ sang $baud...\n")
                    bl.changeBaud(baud, 115200)
                }
                appendLog("Đang nạp tại offset 0x0...\n")
                bl.writeFlash(0, fwBytes, cancelOp) { pct ->
                    updateProgress(pct, "Nạp $pct%")
                }
                bootDetected = false
                appendLog("==> NẠP FIRMWARE THÀNH CÔNG!\n")
                runOnUiThread {
                    setBadge("Nạp thành công", Kind.SUCCESS)
                    setSolution(
                        Kind.SUCCESS,
                        "Nạp Firmware thành công!",
                        "Rút OTG và cắm dongle vào Inverter → kết nối Wi-Fi dg-${mac.replace(":", "").takeLast(6)} (pass 0393656939) → http://192.168.4.1"
                    )
                }
            } finally {
                try { port.close() } catch (_: Exception) {}
            }
        }
    }

    private fun onRestoreClicked() {
        if (!ensureUsbReady()) return
        runTask("Tìm bản gốc...") {
            val port = openSerialPort(115200) ?: throw Exception("Không mở được cổng OTG")
            val mac: String
            try {
                val bl = Esp32C3Bootloader(port)
                if (!bl.sync(4)) throw Exception("No serial data received: Chưa vào Boot Mode")
                mac = bl.readMacFull()
            } finally {
                try { port.close() } catch (_: Exception) {}
            }

            val mac6 = mac.replace(":", "").takeLast(6).uppercase()
            val match = findBackupInDownloads(mac6)
                ?: throw Exception("Không tìm thấy file backup có đuôi -$mac6.bin trong Downloads/LUXPOWER")

            var confirmed = false
            val lock = Object()
            runOnUiThread {
                MaterialAlertDialogBuilder(this)
                    .setTitle("Khôi phục Firmware Gốc")
                    .setMessage("Tìm thấy đúng bản gốc cho chip MAC $mac:\n\n• File: ${match.first}\n• Lưu tại: Downloads/LUXPOWER/\n\nGhi đè toàn bộ Flash về bản gốc?")
                    .setPositiveButton("Khôi phục ngay") { _, _ ->
                        confirmed = true
                        synchronized(lock) { lock.notifyAll() }
                    }
                    .setNegativeButton("Hủy") { _, _ ->
                        confirmed = false
                        synchronized(lock) { lock.notifyAll() }
                    }
                    .setOnCancelListener {
                        confirmed = false
                        synchronized(lock) { lock.notifyAll() }
                    }
                    .show()
            }
            synchronized(lock) { lock.wait() }
            if (!confirmed) {
                appendLog("==> Đã hủy Khôi phục Gốc.\n")
                runOnUiThread { setBadge("Đã hủy", Kind.INFO) }
                return@runTask
            }

            val fwBytes = contentResolver.openInputStream(match.second)?.use { it.readBytes() }
                ?: throw Exception("Không đọc được file ${match.first}")
            val port2 = openSerialPort(115200) ?: throw Exception("Không mở được cổng OTG")
            try {
                val bl = Esp32C3Bootloader(port2)
                if (!bl.sync(4)) throw Exception("Mất kết nối Boot Mode")
                bl.attachSpiFlash()
                val baud = selectedBaud()
                if (baud != 115200) bl.changeBaud(baud, 115200)
                appendLog("==> Đang khôi phục từ ${match.first}...\n")
                bl.writeFlash(0, fwBytes, cancelOp) { pct ->
                    updateProgress(pct, "Khôi phục $pct%")
                }
                bootDetected = false
                appendLog("==> KHÔI PHỤC THÀNH CÔNG!\n")
                runOnUiThread {
                    setBadge("Đã về bản gốc", Kind.SUCCESS)
                    setSolution(Kind.SUCCESS, "Khôi phục Firmware Gốc thành công!", "Đã nạp lại ${match.first}. Cắm dongle vào Inverter để chạy lại bản gốc.")
                }
            } finally {
                try { port2.close() } catch (_: Exception) {}
            }
        }
    }

    private fun ensureUsbReady(): Boolean {
        val drv = currentDriver ?: UsbSerialProber.getDefaultProber().findAllDrivers(usbManager).firstOrNull()
        if (drv == null) {
            setBadge("Chưa cắm OTG", Kind.ERROR)
            setSolution(Kind.ERROR, "Chưa nhận thấy USB-TTL OTG", "Kiểm tra cáp chuyển Type-C OTG trên Samsung S22 Ultra và bấm \"Kết nối OTG\".")
            return false
        }
        currentDriver = drv
        if (!usbManager.hasPermission(drv.device)) {
            scanUsbDevices(requestIfMissing = true)
            return false
        }
        return true
    }

    private fun runTask(badgeText: String, block: () -> Unit) {
        if (!isBusy.compareAndSet(false, true)) return
        cancelOp.set(false)
        runOnUiThread {
            setControlsEnabled(false)
            setBadge(badgeText, Kind.RUNNING)
            updateProgress(0, "0%")
        }
        worker.execute {
            try {
                block()
            } catch (e: Exception) {
                val msg = e.message ?: "Lỗi không xác định"
                appendLog("LỖI: $msg\n")
                runOnUiThread { diagnoseError(msg) }
            } finally {
                isBusy.set(false)
                runOnUiThread { setControlsEnabled(true) }
            }
        }
    }

    private fun setControlsEnabled(enabled: Boolean) {
        btnBackup.isEnabled = enabled
        btnFlash.isEnabled = enabled
        btnRestore.isEnabled = enabled
        btnRefresh.isEnabled = enabled
        btnPickFw.isEnabled = enabled && rbLocal.isChecked
    }

    private fun downloadGithubFirmware(): ByteArray {
        val conn = (URL(GITHUB_FW_URL).openConnection() as HttpURLConnection).apply {
            connectTimeout = 20000
            readTimeout = 60000
        }
        if (conn.responseCode != 200) throw Exception("GitHub trả mã lỗi HTTP ${conn.responseCode}")
        return conn.inputStream.use { it.readBytes() }
    }

    private fun extractSnFromFlash(data: ByteArray): String {
        if (data.size < 0x12000) return ""
        val slice = String(data, 0x9000, 0x9000, Charsets.ISO_8859_1)
        return Regex("DG[0-9A-Z]{8}").find(slice)?.value ?: ""
    }

    private fun saveToDownloadsLuxpower(filename: String, data: ByteArray) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, filename)
                put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
                put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/LUXPOWER")
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw Exception("Không tạo được file trong Downloads/LUXPOWER")
            contentResolver.openOutputStream(uri)?.use { it.write(data) }
        } else {
            @Suppress("DEPRECATION")
            val dir = java.io.File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "LUXPOWER")
            dir.mkdirs()
            java.io.File(dir, filename).writeBytes(data)
        }
    }

    private fun findBackupInDownloads(mac6: String): Pair<String, Uri>? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val suffix = "-$mac6.bin"
            val proj = arrayOf(MediaStore.Downloads._ID, MediaStore.Downloads.DISPLAY_NAME)
            val sort = "${MediaStore.Downloads.DATE_MODIFIED} DESC"
            contentResolver.query(MediaStore.Downloads.EXTERNAL_CONTENT_URI, proj, null, null, sort)?.use { c ->
                val idCol = c.getColumnIndexOrThrow(MediaStore.Downloads._ID)
                val nameCol = c.getColumnIndexOrThrow(MediaStore.Downloads.DISPLAY_NAME)
                while (c.moveToNext()) {
                    val name = c.getString(nameCol) ?: continue
                    if (name.uppercase().endsWith(suffix)) {
                        val uri = ContentUris.withAppendedId(MediaStore.Downloads.EXTERNAL_CONTENT_URI, c.getLong(idCol))
                        return name to uri
                    }
                }
            }
        }
        return null
    }

    private fun diagnoseError(msg: String) {
        val low = msg.lowercase()
        when {
            low.contains("no serial data") || low.contains("boot mode") || low.contains("timeout") -> {
                setBadge("Lỗi Boot Mode", Kind.ERROR)
                setSolution(
                    Kind.ERROR,
                    "Giải pháp: Chưa vào Boot Mode hoặc sai tốc độ",
                    "1) Rút cáp OTG → nối HDMI 12 với GND (16/17) → cắm OTG đợi 2 giây rồi ngắt dây.\n2) Nếu đang dùng 460800 mà bị rớt, hãy hạ Tốc độ xuống 115200."
                )
            }
            low.contains("lỗi cmd") || low.contains("slip") -> {
                setBadge("Nhiễu đường truyền", Kind.ERROR)
                setSolution(
                    Kind.ERROR,
                    "Giải pháp: Giảm tốc độ xuống 115200",
                    "Chọn Tốc độ 115200, rút OTG đưa lại vào Boot Mode rồi chạy lại."
                )
            }
            else -> {
                setBadge("Thất bại", Kind.ERROR)
                setSolution(Kind.ERROR, "Lỗi thực thi", msg)
            }
        }
    }

    private fun updateProgress(pct: Int, label: String) {
        runOnUiThread {
            progressBar.progress = pct
            tvStatus.text = label
        }
    }

    private fun appendLog(text: String) {
        runOnUiThread {
            tvLog.append(text)
            logScroll.post { logScroll.fullScroll(View.FOCUS_DOWN) }
        }
    }

    private enum class Kind { INFO, RUNNING, SUCCESS, ERROR }

    private fun setBadge(text: String, kind: Kind) {
        val (bg, fg) = when (kind) {
            Kind.INFO -> "#E3F2FD" to "#1565C0"
            Kind.RUNNING -> "#FFF3E0" to "#E65100"
            Kind.SUCCESS -> "#E8F5E9" to "#2E7D32"
            Kind.ERROR -> "#FFEBEE" to "#C62828"
        }
        tvBadge.text = "● $text"
        tvBadge.setBackgroundColor(Color.parseColor(bg))
        tvBadge.setTextColor(Color.parseColor(fg))
    }

    private fun setSolution(kind: Kind, title: String, body: String) {
        val (bg, stroke, titleColor) = when (kind) {
            Kind.INFO -> Triple("#EFF6FF", "#93C5FD", "#1D4ED8")
            Kind.RUNNING -> Triple("#FFF7ED", "#FDBA74", "#C2410C")
            Kind.SUCCESS -> Triple("#F0FDF4", "#86EFAC", "#15803D")
            Kind.ERROR -> Triple("#FEF2F2", "#FCA5A5", "#B91C1C")
        }
        cardSolution.setCardBackgroundColor(Color.parseColor(bg))
        cardSolution.strokeColor = Color.parseColor(stroke)
        tvSolutionTitle.setTextColor(Color.parseColor(titleColor))
        tvSolutionTitle.text = title
        tvSolutionBody.text = body
    }
}
