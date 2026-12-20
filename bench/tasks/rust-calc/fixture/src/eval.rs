use crate::env::Env;
use crate::error::CalcError;
use crate::parser::{BinOp, Expr};

/// Evaluates a parsed expression.
pub fn eval(expr: &Expr, env: &Env) -> Result<f64, CalcError> {
    match expr {
        Expr::Number(n) => Ok(*n),
        Expr::Var(name) => env.get(name).ok_or_else(|| CalcError::UnknownVariable(name.clone())),
        Expr::Neg(inner) => Ok(-eval(inner, env)?),
        Expr::Binary(op, left, right) => {
            let l = eval(left, env)?;
            let r = eval(right, env)?;
            match op {
                BinOp::Add => Ok(l + r),
                BinOp::Sub => Ok(l - r),
                BinOp::Mul => Ok(l * r),
                BinOp::Div if r == 0.0 => Err(CalcError::DivisionByZero),
                BinOp::Div => Ok(l / r),
                BinOp::Pow => Ok(l.powf(r)),
            }
        }
    }
}
