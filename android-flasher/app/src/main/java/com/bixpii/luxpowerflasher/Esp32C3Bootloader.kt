package com.bixpii.luxpowerflasher

import com.hoho.android.usbserial.driver.UsbSerialPort
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Giao thức ROM Bootloader ESP32-C3 (SLIP framing) chạy trực tiếp qua UsbSerialPort.
 * Không cần nạp stub hay Python, tương thích USB OTG trên Android.
 */
class Esp32C3Bootloader(private val port: UsbSerialPort) {

    companion object {
        private const val SLIP_END = 0xC0
        private const val SLIP_ESC = 0xDB
        private const val SLIP_ESC_END = 0xDC
        private const val SLIP_ESC_ESC = 0xDD

        private const val CMD_FLASH_BEGIN = 0x02
        private const val CMD_FLASH_DATA = 0x03
        private const val CMD_FLASH_END = 0x04
        private const val CMD_SYNC = 0x08
        private const val CMD_READ_REG = 0x0A
        private const val CMD_SPI_SET_PARAMS = 0x0B
        private const val CMD_SPI_ATTACH = 0x0D
        private const val CMD_READ_FLASH_SLOW = 0x0E
        private const val CMD_CHANGE_BAUDRATE = 0x0F

        private const val EFUSE_MAC_REG0 = 0x60008844
        private const val EFUSE_MAC_REG1 = 0x60008848
        private const val FLASH_WRITE_BLOCK = 1024
        private const val FLASH_READ_CHUNK = 64
    }

    private val rxQueue = ArrayDeque<Byte>()

    private fun slipEncode(packet: ByteArray): ByteArray {
        val out = ByteArrayOutputStream(packet.size + 16)
        out.write(SLIP_END)
        for (b in packet) {
            val v = b.toInt() and 0xFF
            when (v) {
                SLIP_END -> {
                    out.write(SLIP_ESC)
                    out.write(SLIP_ESC_END)
                }
                SLIP_ESC -> {
                    out.write(SLIP_ESC)
                    out.write(SLIP_ESC_ESC)
                }
                else -> out.write(v)
            }
        }
        out.write(SLIP_END)
        return out.toByteArray()
    }

    private fun readByte(timeoutMs: Int): Int {
        if (rxQueue.isNotEmpty()) {
            return rxQueue.removeFirst().toInt() and 0xFF
        }
        val buf = ByteArray(512)
        val n = port.read(buf, timeoutMs)
        if (n <= 0) return -1
        for (i in 1 until n) {
            rxQueue.addLast(buf[i])
        }
        return buf[0].toInt() and 0xFF
    }

    private fun readSlipPacket(timeoutMs: Int): ByteArray? {
        val deadline = System.currentTimeMillis() + timeoutMs
        val out = ByteArrayOutputStream()
        var started = false

        while (System.currentTimeMillis() < deadline) {
            val rem = (deadline - System.currentTimeMillis()).toInt().coerceAtLeast(20)
            val b = readByte(rem)
            if (b < 0) continue

            if (!started) {
                if (b == SLIP_END) {
                    started = true
                    out.reset()
                }
                continue
            }

            if (b == SLIP_END) {
                if (out.size() > 0) return out.toByteArray()
                continue
            }

            if (b == SLIP_ESC) {
                val esc = readByte(rem)
                if (esc < 0) return null
                when (esc) {
                    SLIP_ESC_END -> out.write(SLIP_END)
                    SLIP_ESC_ESC -> out.write(SLIP_ESC)
                    else -> out.write(esc)
                }
            } else {
                out.write(b)
            }
        }
        return null
    }

    private data class Resp(val cmd: Int, val value: Int, val data: ByteArray)

    private fun command(
        cmd: Int,
        payload: ByteArray = ByteArray(0),
        checksum: Int = 0,
        timeoutMs: Int = 1000
    ): Resp {
        val pkt = ByteBuffer.allocate(8 + payload.size).order(ByteOrder.LITTLE_ENDIAN)
        pkt.put(0x00)
        pkt.put(cmd.toByte())
        pkt.putShort(payload.size.toShort())
        pkt.putInt(checksum)
        pkt.put(payload)

        port.write(slipEncode(pkt.array()), 1000)

        val deadline = System.currentTimeMillis() + timeoutMs
        while (System.currentTimeMillis() < deadline) {
            val rem = (deadline - System.currentTimeMillis()).toInt().coerceAtLeast(50)
            val raw = readSlipPacket(rem) ?: break
            if (raw.size < 10) continue
            val bb = ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN)
            val dir = bb.get().toInt() and 0xFF
            val rCmd = bb.get().toInt() and 0xFF
            val rSize = bb.short.toInt() and 0xFFFF
            val rVal = bb.int
            if (dir != 0x01 || rCmd != cmd) continue
            val dataLen = (rSize - 2).coerceAtLeast(0).coerceAtMost(raw.size - 8)
            val data = ByteArray(dataLen)
            if (dataLen > 0) System.arraycopy(raw, 8, data, 0, dataLen)
            val statusIdx = 8 + dataLen
            if (statusIdx < raw.size && (raw[statusIdx].toInt() and 0xFF) != 0) {
                val errCode = if (statusIdx + 1 < raw.size) raw[statusIdx + 1].toInt() and 0xFF else -1
                throw IOException("ROM Bootloader lỗi cmd=0x${cmd.toString(16)}, err=0x${errCode.toString(16)}")
            }
            return Resp(rCmd, rVal, data)
        }
        throw IOException("Timeout chờ phản hồi từ ESP32-C3 (cmd=0x${cmd.toString(16)})")
    }

    fun sync(attempts: Int = 3): Boolean {
        val syncData = ByteArray(36) { 0x55 }
        syncData[0] = 0x07
        syncData[1] = 0x07
        syncData[2] = 0x12
        syncData[3] = 0x20

        for (i in 0 until attempts) {
            try {
                rxQueue.clear()
                command(CMD_SYNC, syncData, timeoutMs = 280)
                // Xả các gói sync dư nếu có
                while (readSlipPacket(40) != null) { /* drain */ }
                return true
            } catch (_: Exception) {
                // Thử lại
            }
        }
        return false
    }

    fun readReg(addr: Int): Int {
        val p = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(addr).array()
        return command(CMD_READ_REG, p, timeoutMs = 500).value
    }

    fun readMacFull(): String {
        val w0 = readReg(EFUSE_MAC_REG0)
        val w1 = readReg(EFUSE_MAC_REG1)
        val mac = byteArrayOf(
            ((w1 ushr 8) and 0xFF).toByte(),
            (w1 and 0xFF).toByte(),
            ((w0 ushr 24) and 0xFF).toByte(),
            ((w0 ushr 16) and 0xFF).toByte(),
            ((w0 ushr 8) and 0xFF).toByte(),
            (w0 and 0xFF).toByte()
        )
        return mac.joinToString(":") { "%02x".format(it) }
    }

    fun attachSpiFlash() {
        val attachPayload = ByteArray(8)
        command(CMD_SPI_ATTACH, attachPayload, timeoutMs = 1000)

        val params = ByteBuffer.allocate(24).order(ByteOrder.LITTLE_ENDIAN)
            .putInt(0)         // id
            .putInt(0x400000)  // 4 MB total size
            .putInt(65536)     // block size
            .putInt(4096)      // sector size
            .putInt(256)       // page size
            .putInt(0xFFFF)    // status mask
            .array()
        command(CMD_SPI_SET_PARAMS, params, timeoutMs = 1000)
    }

    fun changeBaud(newBaud: Int, oldBaud: Int = 115200) {
        if (newBaud == oldBaud) return
        val p = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
            .putInt(newBaud)
            .putInt(oldBaud)
            .array()
        command(CMD_CHANGE_BAUDRATE, p, timeoutMs = 1000)
        port.setParameters(newBaud, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
        Thread.sleep(60)
        rxQueue.clear()
    }

    fun readFlash(
        offset: Int,
        totalSize: Int,
        cancelled: AtomicBoolean,
        onProgress: (Int) -> Unit
    ): ByteArray {
        val out = ByteArrayOutputStream(totalSize)
        var pos = offset
        val end = offset + totalSize
        var lastPct = -1

        while (pos < end) {
            if (cancelled.get()) throw IOException("Đã hủy bởi người dùng")
            val chunk = minOf(FLASH_READ_CHUNK, end - pos)
            val p = ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(pos)
                .putInt(chunk)
                .array()
            val resp = command(CMD_READ_FLASH_SLOW, p, timeoutMs = 1500)
            if (resp.data.size < chunk) {
                throw IOException("Đọc thiếu dữ liệu tại 0x${pos.toString(16)} (${resp.data.size}/$chunk)")
            }
            out.write(resp.data, 0, chunk)
            pos += chunk

            val pct = ((pos - offset).toLong() * 100L / totalSize).toInt()
            if (pct != lastPct) {
                lastPct = pct
                onProgress(pct)
            }
        }
        return out.toByteArray()
    }

    fun writeFlash(
        offset: Int,
        firmware: ByteArray,
        cancelled: AtomicBoolean,
        onProgress: (Int) -> Unit
    ) {
        val numBlocks = (firmware.size + FLASH_WRITE_BLOCK - 1) / FLASH_WRITE_BLOCK
        val beginPayload = ByteBuffer.allocate(16).order(ByteOrder.LITTLE_ENDIAN)
            .putInt(firmware.size)
            .putInt(numBlocks)
            .putInt(FLASH_WRITE_BLOCK)
            .putInt(offset)
            .array()
        command(CMD_FLASH_BEGIN, beginPayload, timeoutMs = 8000)

        var lastPct = -1
        for (seq in 0 until numBlocks) {
            if (cancelled.get()) throw IOException("Đã hủy bởi người dùng")
            val start = seq * FLASH_WRITE_BLOCK
            val copyLen = minOf(FLASH_WRITE_BLOCK, firmware.size - start)
            val block = ByteArray(FLASH_WRITE_BLOCK) { 0xFF.toByte() }
            System.arraycopy(firmware, start, block, 0, copyLen)

            var csum = 0xEF
            for (b in block) {
                csum = csum xor (b.toInt() and 0xFF)
            }

            val pkt = ByteBuffer.allocate(16 + FLASH_WRITE_BLOCK).order(ByteOrder.LITTLE_ENDIAN)
                .putInt(FLASH_WRITE_BLOCK)
                .putInt(seq)
                .putInt(0)
                .putInt(0)
                .put(block)
                .array()
            command(CMD_FLASH_DATA, pkt, checksum = csum, timeoutMs = 3000)

            val pct = ((seq + 1) * 100) / numBlocks
            if (pct != lastPct) {
                lastPct = pct
                onProgress(pct)
            }
        }

        // Kết thúc và reboot chip chạy firmware mới (flag = 0)
        val endPayload = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(0).array()
        try {
            command(CMD_FLASH_END, endPayload, timeoutMs = 1500)
        } catch (_: Exception) {
            // Một số ROM trả lời nhanh rồi reset ngay
        }
    }
}
