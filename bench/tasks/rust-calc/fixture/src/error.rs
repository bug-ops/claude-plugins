use std::fmt;

/// Everything that can go wrong between the source text and the value.
#[derive(Debug, Clone, PartialEq)]
pub enum CalcError {
    /// A character the lexer does not know, with its byte offset.
    UnexpectedChar(char, usize),
    /// A token the parser did not expect, with its index in the token list.
    UnexpectedToken(String, usize),
    /// The input ended in the middle of an expression.
    UnexpectedEnd,
    /// A variable that is not in the environment.
    UnknownVariable(String),
    /// Division by zero.
    DivisionByZero,
    /// A number literal that does not parse.
    BadNumber(String),
}

impl fmt::Display for CalcError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            CalcError::UnexpectedChar(c, at) => write!(f, "unexpected character '{c}' at {at}"),
            CalcError::UnexpectedToken(t, at) => write!(f, "unexpected token {t} at {at}"),
            CalcError::UnexpectedEnd => write!(f, "unexpected end of input"),
            CalcError::UnknownVariable(name) => write!(f, "unknown variable '{name}'"),
            CalcError::DivisionByZero => write!(f, "division by zero"),
            CalcError::BadNumber(s) => write!(f, "bad number '{s}'"),
        }
    }
}

impl std::error::Error for CalcError {}
