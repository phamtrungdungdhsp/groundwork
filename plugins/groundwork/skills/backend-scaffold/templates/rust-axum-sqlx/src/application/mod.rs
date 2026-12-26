//! Business logic: use cases, one module per business domain (`member/`, `invoice/`), named by the
//! business noun, never by an action. Modules never import each other, and files of one module never
//! import each other. Declare each new module here with `pub mod <domain>;`.
