package dev.boox.biblio.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

class Prefs(ctx: Context) {
    private val sp = ctx.getSharedPreferences("biblio", Context.MODE_PRIVATE)

    var fontScale: Float
        get() = sp.getFloat("fontScale", 1f)
        set(v) = sp.edit().putFloat("fontScale", v).apply()

    var lang: String
        get() = sp.getString("lang", "")!!
        set(v) = sp.edit().putString("lang", v).apply()

    var githubToken: String
        get() = sp.getString("githubToken", "")!!
        set(v) = sp.edit().putString("githubToken", v).apply()

    var disabled: Set<String>
        get() = sp.getStringSet("disabled", emptySet())!!.toSet()
        set(v) = sp.edit().putStringSet("disabled", v).apply()

    var catalogs: List<OpdsCatalog>
        get() {
            val arr = JSONArray(sp.getString("catalogs", "[]"))
            return (0 until arr.length()).map {
                val o = arr.getJSONObject(it)
                OpdsCatalog(o.getString("name"), o.getString("url"))
            }
        }
        set(v) {
            val arr = JSONArray()
            v.forEach { arr.put(JSONObject().put("name", it.name).put("url", it.url)) }
            sp.edit().putString("catalogs", arr.toString()).apply()
        }
}
