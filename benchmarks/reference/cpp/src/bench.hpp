#pragma once

#include <godot_cpp/classes/control.hpp>
#include <godot_cpp/classes/node2d.hpp>
#include <godot_cpp/classes/ref_counted.hpp>

// C++ (godot-cpp) implementation of the benchmark contract described in bench/driver/driver.gd.

// Function-local static StringName, the usual godot-cpp/engine idiom for names passed to engine calls.
#define SNAME(m_name) ([]() -> const godot::StringName & { static godot::StringName sn(m_name); return sn; }())

class CppBench : public godot::Control {
	GDCLASS(CppBench, godot::Control)

	int64_t value = 0;
	int64_t counter = 0;

protected:
	static void _bind_methods();

public:
	int64_t get_value() const { return value; }
	void set_value(int64_t p_value) { value = p_value; }

	int64_t ping(int64_t p_i) const { return p_i + 1; }
	double sum3(double a, double b, double c) const { return a + b + c; }
	godot::Vector2 echo_vec2(godot::Vector2 p_v) const { return p_v; }
	godot::String echo_string(const godot::String &p_s) const { return p_s; }
	void on_pinged() { counter++; }

	int64_t b_get_position(int64_t n) const;
	int64_t b_set_position(int64_t n);
	int64_t b_many_args(int64_t n);
	int64_t b_static_call(int64_t n) const;
	int64_t b_conv_int(int64_t n) const;
	int64_t b_conv_float(int64_t n) const;
	int64_t b_conv_bool(int64_t n) const;
	int64_t b_conv_vec2(int64_t n) const;
	int64_t b_conv_vec3(int64_t n) const;
	int64_t b_conv_string(int64_t n) const;
	int64_t b_conv_stringname(int64_t n) const;
	int64_t b_array_build3(int64_t n) const;
	int64_t b_dict_set_get(int64_t n) const;
	int64_t b_pba_build(int64_t n) const;
	int64_t b_create_node(int64_t n) const;
	int64_t b_create_ref(int64_t n) const;
	int64_t b_signal_emit(int64_t n);
	int64_t b_signal_emit_idle(int64_t n);
	int64_t b_signal_connect(int64_t n);
	int64_t b_prop_get(int64_t n);
	int64_t b_prop_set(int64_t n);
};

class CppTick : public godot::Node2D {
	GDCLASS(CppTick, godot::Node2D)

protected:
	static void _bind_methods() {}

public:
	void _process(double) override {}
};

class CppPhysTick : public godot::Node2D {
	GDCLASS(CppPhysTick, godot::Node2D)

protected:
	static void _bind_methods() {}

public:
	void _physics_process(double) override {}
};

class CppLight : public godot::Node2D {
	GDCLASS(CppLight, godot::Node2D)

protected:
	static void _bind_methods() {}
};

class CppRef : public godot::RefCounted {
	GDCLASS(CppRef, godot::RefCounted)

protected:
	static void _bind_methods() {}
};
