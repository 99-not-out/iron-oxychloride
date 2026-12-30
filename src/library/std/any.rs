// std::any: what anything is.

pub trait Any {
    // (known by its name)
    #[provided] #[unsupported]
    fn type_id(&self) -> TypeId;
}

impl<T: ?Sized> Any for T {}

unsupported! { type TypeId; fn type_name, type_name_of_val; }
