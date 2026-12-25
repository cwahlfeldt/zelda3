package com.tenneytech.zelda3

/**
 * A `.ini` file of the game that keeps every line, comment and blank line. It is
 * `IniDocument.swift` of the launcher in Kotlin: it reads keys as the game does (`src/config.c`),
 * and an edit changes only the line with the value.
 */
class IniDocument(text: String) {
    private val lines = text.split("\n").toMutableList()
    private val endsWithNewline = text.endsWith("\n")

    init {
        if (endsWithNewline) lines.removeAt(lines.lastIndex)
    }

    /** "\r" when the file has Windows line ends, as the template does. */
    private val carriageReturn = if (lines.count { it.endsWith("\r") } * 2 > lines.size) "\r" else ""

    val text get() = lines.joinToString("\n") + if (endsWithNewline || lines.isEmpty()) "\n" else ""

    /** The value of the last active `key = value` line of the section, or null. */
    fun value(section: String, key: String): String? =
        activeLines(section, key).lastOrNull()?.let { parse(lines[it]).value }

    /**
     * Sets a key: in its line, or in the line where it is commented out, or after the last key of
     * its section.
     */
    fun set(section: String, key: String, newValue: String) {
        val value = newValue.filter { it != '#' && it != '\n' && it != '\r' }.trim()
        activeLines(section, key).lastOrNull()?.let {
            lines[it] = replaceValue(lines[it], value)
            return
        }
        val line = "$key = $value$carriageReturn"
        commentedLine(section, key)?.let {
            lines[it] = line
            return
        }
        val start = lines.indexOfFirst { parse(it).section.equals(section, ignoreCase = true) }
        if (start < 0) {
            if (lines.lastOrNull()?.isNotBlank() == true) lines += carriageReturn
            lines += "[$section]$carriageReturn"
            lines += line
            return
        }
        val end = (start + 1..lines.lastIndex).firstOrNull { parse(lines[it]).section != null } ?: lines.size
        val last = (start + 1 until end).lastOrNull { parse(lines[it]).key != null } ?: start
        lines.add(last + 1, line)
    }

    private class Line(val section: String? = null, val key: String? = null, val value: String? = null)

    private fun parse(line: String): Line {
        val content = line.substringBefore('#').trim()
        if (content.startsWith("[")) return Line(section = content.drop(1).substringBefore(']'))
        if (content.startsWith("!") || '=' !in content) return Line()
        return Line(key = content.substringBefore('=').trim(), value = content.substringAfter('=').trim())
    }

    /** Keeps the key's spelling, the space after `=` and a comment at the end. */
    private fun replaceValue(line: String, value: String): String {
        val rest = line.substringAfter('=')
        val space = rest.takeWhile { it == ' ' || it == '\t' }.ifEmpty { " " }
        val comment = if ('#' in rest) " #" + rest.substringAfter('#') else if (line.endsWith("\r")) "\r" else ""
        return line.substringBefore('=') + "=" + space + value + comment
    }

    private fun linesOf(section: String): List<Int> {
        var current: String? = null
        return lines.indices.filter {
            parse(lines[it]).section?.let { name -> current = name }
            current.equals(section, ignoreCase = true)
        }
    }

    private fun activeLines(section: String, key: String) =
        linesOf(section).filter { parse(lines[it]).key.equals(key, ignoreCase = true) }

    private fun commentedLine(section: String, key: String) = linesOf(section).firstOrNull {
        val line = lines[it].trim()
        line.startsWith("#") && parse(line.trimStart('#', ' ', '\t')).key.equals(key, ignoreCase = true)
    }
}
