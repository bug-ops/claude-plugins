//! A small calculator: integer and decimal arithmetic with variables.
//!
//! `evaluate("2 * (x + 1)", &env)` lexes, parses, and evaluates an expression.

pub mod env;
pub mod error;
pub mod eval;
pub mod lexer;
pub mod parser;

pub use env::Env;
pub use error::CalcError;

/// Evaluates `source` against the variables in `env`.
pub fn evaluate(source: &str, env: &Env) -> Result<f64, CalcError> {
    let tokens = lexer::tokenize(source)?;
    let expr = parser::parse(&tokens)?;
    eval::eval(&expr, env)
}
