use godot::classes::{Control, INode2D, Input, Node, Node2D, RefCounted};
use godot::builtin::Side;
use godot::prelude::*;
use std::hint::black_box;

struct RustExt;

#[gdextension(entry_symbol = gdext_rust_entry)]
unsafe impl ExtensionLibrary for RustExt {}

#[derive(GodotClass)]
#[class(base=Control, init)]
struct RustBench {
    base: Base<Control>,
    #[var]
    value: i64,
    counter: i64,
}

#[godot_api]
impl RustBench {
    #[signal]
    fn pinged();
    #[signal]
    fn idle();

    #[func]
    fn ping(&self, i: i64) -> i64 {
        i + 1
    }
    #[func]
    fn sum3(&self, a: f64, b: f64, c: f64) -> f64 {
        a + b + c
    }
    #[func]
    fn echo_vec2(&self, v: Vector2) -> Vector2 {
        v
    }
    #[func]
    fn echo_string(&self, s: GString) -> GString {
        s
    }
    #[func]
    fn on_pinged(&mut self) {
        self.counter += 1;
    }

    #[func]
    fn b_get_position(&self, n: i64) -> i64 {
        let base = self.base();
        let mut acc = 0.0f32;
        for _ in 0..n {
            acc += base.get_position().x;
        }
        acc as i64
    }
    #[func]
    fn b_set_position(&mut self, n: i64) -> i64 {
        let mut base = self.base_mut();
        for i in 0..n {
            base.set_position(Vector2::new(i as f32, i as f32));
        }
        n
    }
    #[func]
    fn b_many_args(&mut self, n: i64) -> i64 {
        let mut base = self.base_mut();
        for i in 0..n {
            base.set_anchor_and_offset_ex(Side::from_ord((i & 3) as i32), 0.5, 1.0).push_opposite_anchor(false).done();
        }
        n
    }
    #[func]
    fn b_static_call(&self, n: i64) -> i64 {
        let input = Input::singleton();
        let action = StringName::from("ui_accept");
        let mut acc = 0;
        for _ in 0..n {
            if input.is_action_pressed(&action) {
                acc += 1;
            }
        }
        acc
    }
    #[func]
    fn b_conv_int(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for i in 0..n {
            let v = Variant::from(i);
            acc += v.to::<i64>();
        }
        acc
    }
    #[func]
    fn b_conv_float(&self, n: i64) -> i64 {
        let mut acc = 0.0f64;
        for i in 0..n {
            let v = Variant::from(i as f64);
            acc += v.to::<f64>();
        }
        acc as i64
    }
    #[func]
    fn b_conv_bool(&self, n: i64) -> i64 {
        let mut acc = 0;
        for i in 0..n {
            let v = Variant::from(i & 1 == 1);
            if v.to::<bool>() {
                acc += 1;
            }
        }
        acc
    }
    #[func]
    fn b_conv_vec2(&self, n: i64) -> i64 {
        let mut acc = 0.0f32;
        for i in 0..n {
            let v = Variant::from(Vector2::new(i as f32, i as f32));
            acc += v.to::<Vector2>().x;
        }
        acc as i64
    }
    #[func]
    fn b_conv_vec3(&self, n: i64) -> i64 {
        let mut acc = 0.0f32;
        for i in 0..n {
            let f = i as f32;
            let v = Variant::from(Vector3::new(f, f, f));
            acc += v.to::<Vector3>().x;
        }
        acc as i64
    }
    #[func]
    fn b_conv_string(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for _ in 0..n {
            let v = Variant::from(GString::from("hello world"));
            acc += v.to::<GString>().to_utf8_buffer().len() as i64;
        }
        acc
    }
    #[func]
    fn b_conv_stringname(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for _ in 0..n {
            let v = Variant::from(StringName::from("hello_world"));
            acc += GString::from(&v.to::<StringName>()).len() as i64;
        }
        acc
    }
    #[func]
    fn b_array_build3(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for i in 0..n {
            let mut a = VarArray::new();
            a.push(&i.to_variant());
            a.push(&i.to_variant());
            a.push(&i.to_variant());
            acc += a.len() as i64 + a.at(0).to::<i64>();
        }
        acc
    }
    #[func]
    fn b_dict_set_get(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for i in 0..n {
            let mut d = VarDictionary::new();
            d.set("a", i);
            d.set("b", i);
            acc += d.at("a").to::<i64>();
        }
        acc
    }
    #[func]
    fn b_pba_build(&self, n: i64) -> i64 {
        let mut acc = 0i64;
        for _ in 0..n {
            let mut p = PackedByteArray::new();
            for j in 0..16u8 {
                p.push(j);
            }
            acc += p.len() as i64 + p[3] as i64;
        }
        acc
    }
    #[func]
    fn b_create_node(&self, n: i64) -> i64 {
        for _ in 0..n {
            let node = Node::new_alloc();
            black_box(&node);
            node.free();
        }
        n
    }
    #[func]
    fn b_create_ref(&self, n: i64) -> i64 {
        for _ in 0..n {
            let r = RefCounted::new_gd();
            black_box(&r);
        }
        n
    }
    #[func]
    fn b_signal_emit(&mut self, n: i64) -> i64 {
        for _ in 0..n {
            self.base_mut().emit_signal("pinged", &[]);
        }
        self.counter
    }
    #[func]
    fn b_signal_emit_idle(&mut self, n: i64) -> i64 {
        for _ in 0..n {
            self.base_mut().emit_signal("idle", &[]);
        }
        n
    }
    #[func]
    fn b_signal_connect(&mut self, n: i64) -> i64 {
        let c = Callable::from_object_method(&self.to_gd(), "on_pinged");
        let mut base = self.base_mut();
        for _ in 0..n {
            base.connect("idle", &c);
            base.disconnect("idle", &c);
        }
        n
    }
    #[func]
    fn b_prop_get(&self, n: i64) -> i64 {
        let base = self.base();
        let mut acc = 0.0f32;
        for _ in 0..n {
            acc += base.get("position").to::<Vector2>().x;
        }
        acc as i64
    }
    #[func]
    fn b_prop_set(&mut self, n: i64) -> i64 {
        let mut base = self.base_mut();
        for i in 0..n {
            base.set("position", &Vector2::new(i as f32, i as f32).to_variant());
        }
        n
    }
}

#[derive(GodotClass)]
#[class(base=Node2D, init)]
struct RustTick {
    base: Base<Node2D>,
}
#[godot_api]
impl INode2D for RustTick {
    fn process(&mut self, _delta: f64) {}
}

#[derive(GodotClass)]
#[class(base=Node2D, init)]
struct RustPhysTick {
    base: Base<Node2D>,
}
#[godot_api]
impl INode2D for RustPhysTick {
    fn physics_process(&mut self, _delta: f64) {}
}

#[derive(GodotClass)]
#[class(base=Node2D, init)]
struct RustLight {
    base: Base<Node2D>,
}

#[derive(GodotClass)]
#[class(base=RefCounted, init)]
struct RustRef {
    base: Base<RefCounted>,
}
