local M = {}

-- Single-pass Python extractor:
--   - exit 0: cover image written to cover_out
--   - exit 2: no cover found; formatted ANSI metadata written to meta_out (negative cover cache)
local EXTRACT_EPUB = [[
import os, posixpath, re, sys, urllib.parse, zipfile
import xml.etree.ElementTree as ET

epub_path, cover_out, meta_out = sys.argv[1], sys.argv[2], sys.argv[3]
RASTER_EXTS = (".jpg", ".jpeg", ".png", ".webp", ".gif", ".bmp")

def local(tag):
    return tag.rsplit("}", 1)[-1] if "}" in tag else tag

def clean(s):
    s = re.sub(r"<[^>]+>", "", s or "")
    return re.sub(r"\s+", " ", s).strip()

def write_atomic(path, content):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(content)
    os.replace(tmp, path)

def parse_opf(zf, names):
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
    opf_root = None
    if opf_path and opf_path in names:
        try:
            opf_root = ET.fromstring(zf.read(opf_path))
        except Exception:
            opf_root = None
    return opf_path, opf_root

def find_cover(names_list, names, opf_path, opf_root):
    if opf_path and opf_root is not None:
        opf_dir = posixpath.dirname(opf_path)
        items = {}
        cover_id = None
        cover_href = None
        for el in opf_root.iter():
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

    raster = [n for n in names_list if n.lower().endswith(RASTER_EXTS)]
    for n in raster:
        if "cover" in n.lower():
            return n
    return raster[0] if raster else None

def format_meta(opf_root):
    if opf_root is None:
        return "EPUB (sin metadatos)\n"
    meta = {}
    for el in opf_root.iter():
        t = local(el.tag).lower()
        if t in ("title", "creator", "language", "publisher", "date", "description") and el.text:
            val = clean(el.text)
            if val:
                meta.setdefault(t, []).append(val)
    out = []
    if "title" in meta:
        out.append(f"\033[1;36m{meta['title'][0]}\033[0m\n")
    for label, key in (("Autor", "creator"), ("Editorial", "publisher"), ("Idioma", "language"), ("Fecha", "date")):
        if key in meta:
            out.append(f"\033[33m{label}:\033[0m " + ", ".join(meta[key]))
    if "description" in meta:
        out.append(f"\n\033[2m{meta['description'][0]}\033[0m")
    return "\n".join(out) + "\n" if out else "EPUB (sin metadatos)\n"

try:
    with zipfile.ZipFile(epub_path, "r") as zf:
        names_list = zf.namelist()
        names = set(names_list)
        opf_path, opf_root = parse_opf(zf, names)
        cover = find_cover(names_list, names, opf_path, opf_root)
        if cover:
            with open(cover_out, "wb") as f:
                f.write(zf.read(cover))
            sys.exit(0)
        write_atomic(meta_out, format_meta(opf_root))
        sys.exit(2)
except Exception:
    sys.exit(1)
]]

function M:peek(job)
	local start, cache = os.clock(), ya.file_cache(job)
	if not cache then
		return
	end

	local meta_cache = Url(tostring(cache) .. ".meta")
	local ok, err = self:preload(job)
	if ok and not err and fs.cha(cache) then
		ya.sleep(math.max(0, rt.preview.image_delay / 1000 + start - os.clock()))
		local _, show_err = ya.image_show(cache, job.area)
		ya.preview_widget(job, show_err)
		return
	end

	if fs.cha(meta_cache) then
		local f = io.open(tostring(meta_cache), "r")
		if f then
			local content = f:read("*a")
			f:close()
			local opt = { ansi = true, tab_size = rt.preview.tab_size, wrap = "yes", width = job.area.w }
			local lines = ui.lines(content, opt)
			ya.preview_widget(job, ui.Text(lines):area(job.area))
			return
		end
	end

	return require("archive"):peek(job)
end

function M:seek() end

function M:preload(job)
	local cache = ya.file_cache(job)
	if not cache then
		return false
	end

	local meta_cache = Url(tostring(cache) .. ".meta")
	-- Cache hit: either cover image OR cached metadata (negative cover cache)
	if fs.cha(cache) or fs.cha(meta_cache) then
		return true
	end

	local tmp = Url(tostring(cache) .. ".cover")
	local output = Command("python3")
		:arg({ "-c", EXTRACT_EPUB, tostring(job.file.path), tostring(tmp), tostring(meta_cache) })
		:output()

	if not output then
		fs.remove("file", tmp)
		return false
	end

	if output.status.success and fs.cha(tmp) then
		local ok, err = ya.image_precache(tmp, cache)
		fs.remove("file", tmp)
		return ok, err
	end

	fs.remove("file", tmp)
	if fs.cha(meta_cache) then
		return true
	end
	return false
end

return M
