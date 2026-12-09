#include "bench.hpp"

#include <godot_cpp/classes/input.hpp>
#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/memory.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>
#include <godot_cpp/variant/variant.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

using namespace godot;

void CppBench::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_value"), &CppBench::get_value);
	ClassDB::bind_method(D_METHOD("set_value", "value"), &CppBench::set_value);
	ADD_PROPERTY(PropertyInfo(Variant::INT, "value"), "set_value", "get_value");

	ADD_SIGNAL(MethodInfo("pinged"));
	ADD_SIGNAL(MethodInfo("idle"));

	ClassDB::bind_method(D_METHOD("ping", "i"), &CppBench::ping);
	ClassDB::bind_method(D_METHOD("sum3", "a", "b", "c"), &CppBench::sum3);
	ClassDB::bind_method(D_METHOD("echo_vec2", "v"), &CppBench::echo_vec2);
	ClassDB::bind_method(D_METHOD("echo_string", "s"), &CppBench::echo_string);
	ClassDB::bind_method(D_METHOD("on_pinged"), &CppBench::on_pinged);

#define BIND_BENCH(m_name) ClassDB::bind_method(D_METHOD("b_" #m_name, "n"), &CppBench::b_##m_name)
	BIND_BENCH(get_position);
	BIND_BENCH(set_position);
	BIND_BENCH(many_args);
	BIND_BENCH(static_call);
	BIND_BENCH(conv_int);
	BIND_BENCH(conv_float);
	BIND_BENCH(conv_bool);
	BIND_BENCH(conv_vec2);
	BIND_BENCH(conv_vec3);
	BIND_BENCH(conv_string);
	BIND_BENCH(conv_stringname);
	BIND_BENCH(array_build3);
	BIND_BENCH(dict_set_get);
	BIND_BENCH(pba_build);
	BIND_BENCH(create_node);
	BIND_BENCH(create_ref);
	BIND_BENCH(signal_emit);
	BIND_BENCH(signal_emit_idle);
	BIND_BENCH(signal_connect);
	BIND_BENCH(prop_get);
	BIND_BENCH(prop_set);
#undef BIND_BENCH
}

int64_t CppBench::b_get_position(int64_t n) const {
	double acc = 0.0;
	for (int64_t i = 0; i < n; i++) {
		acc += get_position().x;
	}
	return (int64_t)acc;
}

int64_t CppBench::b_set_position(int64_t n) {
	for (int64_t i = 0; i < n; i++) {
		set_position(Vector2(i, i));
	}
	return n;
}

int64_t CppBench::b_many_args(int64_t n) {
	for (int64_t i = 0; i < n; i++) {
		set_anchor_and_offset((Side)(i & 3), 0.5, 1.0, false);
	}
	return n;
}

int64_t CppBench::b_static_call(int64_t n) const {
	Input *input = Input::get_singleton();
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		if (input->is_action_pressed(SNAME("ui_accept"))) {
			acc++;
		}
	}
	return acc;
}

int64_t CppBench::b_conv_int(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = i;
		acc += (int64_t)v;
	}
	return acc;
}

int64_t CppBench::b_conv_float(int64_t n) const {
	double acc = 0.0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = (double)i;
		acc += (double)v;
	}
	return (int64_t)acc;
}

int64_t CppBench::b_conv_bool(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = (i & 1) == 1;
		if ((bool)v) {
			acc++;
		}
	}
	return acc;
}

int64_t CppBench::b_conv_vec2(int64_t n) const {
	double acc = 0.0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = Vector2(i, i);
		acc += Vector2(v).x;
	}
	return (int64_t)acc;
}

int64_t CppBench::b_conv_vec3(int64_t n) const {
	double acc = 0.0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = Vector3(i, i, i);
		acc += Vector3(v).x;
	}
	return (int64_t)acc;
}

int64_t CppBench::b_conv_string(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = String("hello world");
		acc += String(v).to_utf8_buffer().size();
	}
	return acc;
}

int64_t CppBench::b_conv_stringname(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Variant v = SNAME("hello_world");
		acc += String(StringName(v)).length();
	}
	return acc;
}

int64_t CppBench::b_array_build3(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Array a;
		a.push_back(i);
		a.push_back(i);
		a.push_back(i);
		acc += a.size() + (int64_t)a[0];
	}
	return acc;
}

int64_t CppBench::b_dict_set_get(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		Dictionary d;
		d["a"] = i;
		d["b"] = i;
		acc += (int64_t)d["a"];
	}
	return acc;
}

int64_t CppBench::b_pba_build(int64_t n) const {
	int64_t acc = 0;
	for (int64_t i = 0; i < n; i++) {
		PackedByteArray p;
		for (int j = 0; j < 16; j++) {
			p.push_back(j);
		}
		acc += p.size() + p[3];
	}
	return acc;
}

int64_t CppBench::b_create_node(int64_t n) const {
	for (int64_t i = 0; i < n; i++) {
		Node *node = memnew(Node);
		memdelete(node);
	}
	return n;
}

int64_t CppBench::b_create_ref(int64_t n) const {
	for (int64_t i = 0; i < n; i++) {
		Ref<RefCounted> r;
		r.instantiate();
	}
	return n;
}

int64_t CppBench::b_signal_emit(int64_t n) {
	for (int64_t i = 0; i < n; i++) {
		emit_signal(SNAME("pinged"));
	}
	return counter;
}

int64_t CppBench::b_signal_emit_idle(int64_t n) {
	for (int64_t i = 0; i < n; i++) {
		emit_signal(SNAME("idle"));
	}
	return n;
}

int64_t CppBench::b_signal_connect(int64_t n) {
	Callable c(this, SNAME("on_pinged"));
	for (int64_t i = 0; i < n; i++) {
		connect(SNAME("idle"), c);
		disconnect(SNAME("idle"), c);
	}
	return n;
}

int64_t CppBench::b_prop_get(int64_t n) {
	double acc = 0.0;
	for (int64_t i = 0; i < n; i++) {
		acc += Vector2(get(SNAME("position"))).x;
	}
	return (int64_t)acc;
}

int64_t CppBench::b_prop_set(int64_t n) {
	for (int64_t i = 0; i < n; i++) {
		set(SNAME("position"), Vector2(i, i));
	}
	return n;
}
