// clippy の警告(needless_return)を 1 件わざと出す。診断が reviewdog 経由で出ることの確認用
pub fn add(a: i32, b: i32) -> i32 {
    return a + b;
}
