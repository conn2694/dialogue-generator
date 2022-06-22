extends ConfirmationDialog


# Declare member variables here. Examples:
# var a = 2
# var b = "text"


# Called when the node enters the scene tree for the first time.
func _ready():
	pass # Replace with function body.
	self.get_ok().text = "Yes"
	self.get_cancel().text = "No"


# Called every frame. 'delta' is the elapsed time since the previous frame.
#func _process(delta):
#	pass


func _on_Delete_pressed():
	self.popup_centered()
