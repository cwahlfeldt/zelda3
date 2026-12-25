package com.tenneytech.zelda3

import android.content.Context
import android.net.Uri
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/** The game's folder: the app's own files. The game (`host.c`) makes it its current folder. */
class GameFolder(private val context: Context) {
    private val folder: File = context.filesDir
    private val rom = File(folder, "zelda3.sfc")

    /** The game can start: it has its data, or the ROM to make it from. */
    val isReady get() = rom.exists() || File(folder, "zelda3_assets.dat").exists()

    val settings get() = Settings(folder, Schema(context.assets.open("settings.json").bufferedReader().readText()))

    /** Copies the settings template and the shaders of the app, and writes the first settings. */
    fun prepare() {
        copyAsset("zelda3.ini")
        File(folder, "shaders").mkdirs()
        for (name in context.assets.list("shaders").orEmpty()) copyAsset("shaders/$name")
        settings.writeFirst()
    }

    private fun copyAsset(name: String) {
        val data = context.assets.open(name).use { it.readBytes() }
        val copy = File(folder, name)
        if (!copy.exists() || !copy.readBytes().contentEquals(data)) copy.writeBytes(data)
    }

    /** Copies the ROM that this app was built with (`build.sh --rom`). False if there is none. */
    fun installIncluded(): Boolean {
        val data = try {
            context.assets.open("zelda3.sfc").use { it.readBytes() }
        } catch (e: IOException) {
            return false
        }
        return install(data) == null
    }

    /** Copies the player's ROM to the folder. Returns what is wrong with it, or null. */
    fun install(file: Uri): String? {
        val data = try {
            context.contentResolver.openInputStream(file)?.use { it.readAtMost(MAX_SIZE) }
        } catch (e: IOException) {
            null
        } catch (e: SecurityException) {
            null
        } ?: return context.getString(R.string.rom_unreadable)
        return install(data)
    }

    private fun install(data: ByteArray): String? {
        if (!isTheRom(data)) return context.getString(R.string.rom_wrong)
        val copy = File(folder, "zelda3.sfc.new")
        return try {
            copy.writeBytes(data)
            if (copy.renameTo(rom)) null else context.getString(R.string.rom_not_copied)
        } catch (e: IOException) {
            copy.delete()
            context.getString(R.string.rom_not_copied)
        }
    }

    companion object {
        /** The ROM has 1 MB. The player can choose any file, so do not read a film to its end. */
        private const val MAX_SIZE = 8 shl 20

        private fun java.io.InputStream.readAtMost(size: Int): ByteArray {
            val out = java.io.ByteArrayOutputStream()
            val part = ByteArray(1 shl 16)
            while (out.size() < size) {
                val count = read(part)
                if (count < 0) break
                out.write(part, 0, count)
            }
            return out.toByteArray()
        }

        /** The US version, by its SHA-1 without a copier's header, as in `RomCheck.swift`. */
        fun isTheRom(data: ByteArray): Boolean {
            val header = if (data.size and 0xFFFFF == 0x200) 0x200 else 0
            val hash = MessageDigest.getInstance("SHA-1").run {
                update(data, header, data.size - header)
                digest()
            }
            return hash.joinToString("") { "%02X".format(it) } == "6D4F10A8B10E10DBE624CB23CF03B88BB8252973"
        }
    }
}
