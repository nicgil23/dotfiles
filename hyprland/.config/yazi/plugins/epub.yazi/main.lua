local M = {}

local EXTRACT_COVER = [[
import posixpath, sys, urllib.parse, zipfile
import xml.etree.ElementTree as ET

epub_path, out_path = sys.argv[1], sys.argv[2]
RASTER_EXTS = (".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp")

def local(tag):
    return tag.rsplit("}", 1)[-1] if "}" in tag else tag

def find_cover(zf):
    names = set(zf.namelist())
    opf_path = None
    if "META-INF/container.xml" in names:
        try:
            root = ET.fromstring(zf.read("META-INF/container.xml"))
            for el in root.iter():
                if local(el.tag) == "rootfile" and el.attrib.get("full-path"):
                    opf_path = el.attrib["full-path"]
                    break
        except Exception:
            pass

    if not opf_path:
        for n in names:
            if n.lower().endswith(".opf"):
                opf_path = n
                break

    if opf_path and opf_path in names:
        opf_dir = posixpath.dirname(opf_path)
        try:
            root = ET.fromstring(zf.read(opf_path))
            items = {}
            cover_id = None
            cover_href = None

            for el in root.iter():
                t = local(el.tag)
                if t == "meta" and el.attrib.get("name", "").lower() == "cover":
                    cover_id = el.attrib.get("content")
                elif t == "item":
                    iid = el.attrib.get("id", "")
                    href = el.attrib.get("href", "")
                    mtype = el.attrib.get("media-type", "").lower()
                    props = el.attrib.get("properties", "").split()
                    if href:
                        items[iid] = (href, mtype)
                        if "cover-image" in props and mtype.startswith("image/") and "svg" not in mtype:
                            cover_href = href

            def resolve(href):
                h = urllib.parse.unquote(href)
                full = posixpath.normpath(posixpath.join(opf_dir, h)) if opf_dir else h
                return full if full in names else None

            if cover_href:
                p = resolve(cover_href)
                if p:
                    return p

            if cover_id and cover_id in items:
                href, mtype = items[cover_id]
                if mtype.startswith("image/") and "svg" not in mtype:
                    p = resolve(href)
                    if p:
                        return p

            for iid, (href, mtype) in items.items():
                if mtype.startswith("image/") and "svg" not in mtype:
                    if "cover" in iid.lower() or "cover" in href.lower():
                        p = resolve(href)
                        if p:
                            return p
        except Exception:
            pass

    raster = [n for n in zf.namelist() if n.lower().endswith(RASTER_EXTS)]
    for n in raster:
        if "cover" in n.lower():
            return n
    return raster[0] if raster else None

try:
    with zipfile.ZipFile(epub_path, "r") as zf:
        cover = find_cover(zf)
        if not cover:
            sys.exit(2)
        with open(out_path, "wb") as f:
            f.write(zf.read(cover))
except Exception:
    sys.exit(1)
]]

local EXTRACT_META = [[
import re, sys, zipfile
import xml.etree.ElementTree as ET

epub_path = sys.argv[1]

def local(tag):
    return tag.rsplit("}", 1)[-1] if "}" in tag else tag

def clean(s):
    s = re.sub(r"<[^>]+>", "", s or "")
    return re.sub(r"\s+", " ", s).strip()

with zipfile.ZipFile(epub_path, "r") as zf:
    names = zf.namelist()
    opf_path = None
    if "META-INF/container.xml" in names:
        root = ET.fromstring(zf.read("META-INF/container.xml"))
        for el in root.iter():
            if local(el.tag) == "rootfile" and el.attrib.get("full-path"):
                opf_path = el.attrib["full-path"]
                break
    if not opf_path:
        opf_path = next((n for n in names if n.lower().endswith(".opf")), None)
    if not opf_path:
        print("EPUB (sin metadatos)")
        sys.exit(0)

    root = ET.fromstring(zf.read(opf_path))
    meta = {}
    for el in root.iter():
        t = local(el.tag).lower()
        if t in ("title", "creator", "language", "publisher", "date", "description") and el.text:
            val = clean(el.text)
            if val:
                meta.setdefault(t, []).append(val)

    def show(label, key, color):
        if key in meta:
            print(f"\033[{color}m{label}:\033[0m " + ", ".join(meta[key]))

    if "title" in meta:
        print(f"\033[1;36m{meta['title'][0]}\033[0m\n")
    show("Autor", "creator", "33")
    show("Editorial", "publisher", "33")
    show("Idioma", "language", "33")
    show("Fecha", "date", "33")
    if "description" in meta:
        print(f"\n\033[2m{meta['description'][0]}\033[0m")
]]

function M:peek(job)
	local start, cache = os.clock(), ya.file_cache(job)
	if not cache then
		return
	end

	local ok, err = self:preload(job)
	if ok and not err and fs.cha(cache) then
		ya.sleep(math.max(0, rt.preview.image_delay / 1000 + start - os.clock()))
		local _, show_err = ya.image_show(cache, job.area)
		ya.preview_widget(job, show_err)
		return
	end

	-- Fallback: mostrar metadatos del EPUB si no tiene portada
	local output = Command("python3")
		:arg({ "-c", EXTRACT_META, tostring(job.file.path) })
		:output()

	if not output or not output.status.success then
		return require("archive"):peek(job)
	end

	local opt = { ansi = true, tab_size = rt.preview.tab_size, wrap = "yes", width = job.area.w }
	local lines = ui.lines(output.stdout, opt)
	ya.preview_widget(job, ui.Text(lines):area(job.area))
end

function M:seek() end

function M:preload(job)
	local cache = ya.file_cache(job)
	if not cache or fs.cha(cache) then
		return true
	end

	local tmp = Url(tostring(cache) .. ".cover")
	local output = Command("python3")
		:arg({ "-c", EXTRACT_COVER, tostring(job.file.path), tostring(tmp) })
		:output()

	if not output or not output.status.success or not fs.cha(tmp) then
		fs.remove("file", tmp)
		return false
	end

	local ok, err = ya.image_precache(tmp, cache)
	fs.remove("file", tmp)
	return ok, err
end

return M
