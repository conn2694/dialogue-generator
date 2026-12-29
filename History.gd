extends Node

# Undo/redo for the whole open file.
#
# Instead of every control reporting its own changes, we take a snapshot of all
# the objects and pages after each input and compare it to the previous one. If
# something is different it becomes a new undo step. This means that new controls
# work with undo automatically, as long as their value gets saved by savePage()

const MAX_STEPS = 200
const MERGE_TIME = 1000 # typing with pauses shorter than this (ms) is a single step

# The text boxes that are part of the page. Any other one (colors, preset names,
# file names...) isn't saved as you type, so those keep Godot's built in undo
const PAGE_FIELDS = [
	"Name box/TextEdit",
	"Options/Option1",
	"Options/Option2",
	"Options/Option3",
	"Note/NoteWindow/TextEdit"
]

var pageScene = preload("res://page.tscn")
var objScene = preload("res://object.tscn")

# Every step has:
#	doc: snapshot of the file after the change
#	before/after: where the user was before and after the change
#	kind: what type of typing it was, empty if it wasn't typing
var steps = []
var index = 0 # the step we're currently at

var lastView = {}
var pending = false # there was an input, so something may have changed
var kind = ""
var canMerge = false # false once the user does something other than typing
var lastEditTime = 0
var wordStart = false
var lastWasSpace = false

onready var main = get_node("..")
onready var page = get_node("../Page")
onready var objectList = get_node("../Object/CurrentObject")


# Forget everything, used when a file is opened
func reset():
	lastView = getView()
	steps = [{"doc": getDoc(), "before": lastView, "after": lastView, "kind": ""}]
	index = 0
	pending = false
	kind = ""
	canMerge = false


# Children get inputs before their parents, so here nothing has reacted to it yet
func _input(event):
	if (steps.empty() or !(event is InputEventKey or event is InputEventMouseButton)):
		return

	if (event.pressed):
		# record what the last input did before this one changes anything else
		if (pending):
			check()
		if (event is InputEventKey):
			readKey(event)
		else:
			kind = ""
			canMerge = false
	pending = true


func _process(_delta):
	# wait for the mouse to be let go so that dragging a slider is a single step
	if (pending and !Input.is_mouse_button_pressed(BUTTON_LEFT)):
		check()


# Figure out if a key is typing, and if it starts a new word
func readKey(event):
	if (event.scancode in [KEY_SHIFT, KEY_CONTROL, KEY_ALT, KEY_META, KEY_CAPSLOCK]):
		return

	kind = ""
	wordStart = false
	var target = getTypingTarget()
	if (target == "" or event.control):
		canMerge = false
		return

	if (event.scancode in [KEY_BACKSPACE, KEY_DELETE]):
		kind = "erase " + target
	elif (event.unicode != 0 or event.alt or event.scancode in [KEY_ENTER, KEY_KP_ENTER]):
		kind = "type " + target
		var isSpace = event.scancode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]
		wordStart = lastWasSpace and !isSpace
		lastWasSpace = isSpace
	else: # arrow keys and such
		canMerge = false


# What the user is typing in, empty if it's nothing that belongs to the page
func getTypingTarget():
	var field = getFocusedField()
	if (field != null):
		var path = str(main.get_path_to(field))
		return path if path in PAGE_FIELDS else ""
	return "dialogue" if main.textSelected else ""


func getFocusedField():
	var focused = objectList.get_focus_owner()
	if (focused is LineEdit or focused is TextEdit):
		return focused
	return null


# Pop ups and text boxes that aren't part of the page handle undo by themselves
func usesOwnUndo():
	var focused = objectList.get_focus_owner()
	if (focused == null):
		return false
	var node = focused
	while (node != main and node != null):
		if (node is Popup):
			return true
		node = node.get_parent()
	return getFocusedField() != null and !(str(main.get_path_to(focused)) in PAGE_FIELDS)


func undo():
	if (steps.empty() or usesOwnUndo()):
		return
	check()
	if (index > 0):
		var view = steps[index]["before"]
		index -= 1
		restore(steps[index]["doc"], view)
	# don't let a focused text box do its own undo on top of ours
	get_tree().set_input_as_handled()


func redo():
	if (steps.empty() or usesOwnUndo()):
		return
	check()
	if (index < steps.size()-1):
		index += 1
		restore(steps[index]["doc"], steps[index]["after"])
	get_tree().set_input_as_handled()


# Compare the current state to the last step, and add a new one if it changed
func check():
	pending = false
	var doc = getDoc()
	var view = getView()
	var current = steps[index]
	var changed = getChangedPages(current["doc"], doc)

	if (doc["layout"] == current["doc"]["layout"]):
		var movedPage = getKey(view) != getKey(lastView)
		# Opening a page can tidy up how it's saved (like removing default values),
		# that isn't something the user did so it shouldn't be a step
		if (changed.empty() or (movedPage and changed == [getKey(view)])):
			current["doc"] = doc
			if (JSON.print(view) != JSON.print(lastView)):
				canMerge = false
			lastView = view
			return

	var time = OS.get_ticks_msec()
	if (canMerge and kind != "" and kind == current["kind"] and !wordStart
	and index == steps.size()-1 and time - lastEditTime < MERGE_TIME):
		current["doc"] = doc
		current["after"] = view
	else:
		# anything that was undone can't be redone after a new change
		steps.resize(index+1)
		steps.append({"doc": doc, "before": lastView, "after": view, "kind": kind})
		if (steps.size() > MAX_STEPS):
			steps.pop_front()
		index = steps.size()-1

	canMerge = true
	lastEditTime = time
	lastView = view


# Where the user is
func getView():
	return {
		"object": page.currObject,
		"page": page.currentPage.name,
		"label": page.get_node("CurrentPage").text,
		"letter": main.currLetter,
		"marker": main.currMarker
	}

func getKey(view):
	return view["object"] + "/" + view["page"]


# Snapshot of every object and page
func getDoc():
	page.currentPage.savePage() # get the values from the controls

	var old = steps[index]["doc"]["pages"] if !steps.empty() else {}
	var objects = []
	var pages = {}
	for object in page.get_node("Pages").get_children():
		if (object.is_queued_for_deletion()):
			continue
		var names = []
		for i in object.get_children():
			if (i.is_queued_for_deletion()):
				continue
			names.append(i.name)
			var data = getPageData(i)
			# sorted, since the order of the keys can change without any edits
			var text = JSON.print(data, "", true)
			var key = object.name + "/" + i.name
			# share pages that didn't change between steps to save memory
			if (old.has(key) and old[key]["text"] == text):
				pages[key] = old[key]
			else:
				pages[key] = {"text": text, "data": data}
		objects.append({
			"name": object.name,
			"initial": object.initial,
			"pageCount": object.pageCount,
			"pages": names
		})
	return {"objects": objects, "layout": JSON.print(objects), "pages": pages}


func getPageData(node):
	var info = node.info.duplicate(true)
	# The links in info are only correct right after saving to a file, the real
	# ones are in the node. Clear them so saving doesn't look like a change
	var content = info["content"]
	content[1]["divert"] = ""
	content[1]["previous"] = ""
	for i in range(2, content.size()):
		content[i]["linkpath"] = ""
	return {
		"info": info,
		"divert": node.divert,
		"previous": node.previous,
		"option1": node.option1,
		"option2": node.option2,
		"option3": node.option3
	}


func getChangedPages(old, new):
	var changed = []
	for key in new["pages"]:
		if (!old["pages"].has(key) or old["pages"][key]["text"] != new["pages"][key]["text"]):
			changed.append(key)
	return changed


# Rebuild everything from a snapshot, similar to loading a file
func restore(doc, view):
	var field = getFocusedField()
	page.buttonPressed = true # stops the controls from overwriting the markers

	for i in page.get_node("Pages").get_children():
		i.free()
	objectList.clear()

	for object in doc["objects"]:
		var folder = objScene.instance()
		folder.name = object["name"]
		folder.initial = object["initial"]
		folder.pageCount = object["pageCount"]
		page.get_node("Pages").add_child(folder)
		objectList.add_item(object["name"])
		if (object["name"] == view["object"]):
			objectList.select(objectList.get_item_count()-1)

		for pageName in object["pages"]:
			var data = doc["pages"][object["name"] + "/" + pageName]["data"]
			var pageInstance = pageScene.instance()
			pageInstance.name = pageName
			folder.add_child(pageInstance)
			pageInstance.info = data["info"].duplicate(true)
			pageInstance.divert = data["divert"]
			pageInstance.previous = data["previous"]
			pageInstance.option1 = data["option1"]
			pageInstance.option2 = data["option2"]
			pageInstance.option3 = data["option3"]
			pageInstance.updateFileValues() # put the links back

	var folder = page.get_node("Pages/" + view["object"])
	page.currObject = view["object"]
	page.currentPage = folder.get_node(view["page"])
	page.currObjName = view["page"]
	page.initialPage = folder.get_node(folder.initial)

	# remove the marker sprites right away so they don't get mixed with the new ones
	for i in main.get_node("TextDrawer/Markers").get_children():
		i.free()
	page.checkButtons()
	page.updateControls()

	# updateControls puts us at the end of the text, go back to where the change was
	main.currLetter = view["letter"]
	main.currMarker = view["marker"]
	main.updateControls()
	page.unfocus()
	main.unfocus_all()
	page.get_node("CurrentPage").text = view["label"]
	page.buttonPressed = false

	# keep typing in the same text box if we were in one
	if (field != null):
		field.grab_focus()
		field.caret_position = field.text.length()
		main.textSelected = false
		main.get_node("TextDrawer/cursor").stop()
		main.get_node("TextDrawer/cursor").frame = 1

	steps[index]["doc"] = getDoc()
	lastView = view
	pending = false
	canMerge = false
