class_name Relay
extends RefCounted
## Small message relay interface for online play. One room code is one channel:
## every peer on the same code receives every message the others send.

signal opened
signal joined
signal message_received(data: Dictionary)
signal closed(reason: String)


func connect_room(_url: String, _code: String) -> void:
	pass


func send_message(_data: Dictionary) -> void:
	pass


func poll(_delta: float) -> void:
	pass


func leave() -> void:
	pass


func is_joined() -> bool:
	return false
