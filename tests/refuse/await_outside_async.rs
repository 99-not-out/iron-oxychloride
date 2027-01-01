// An `.await` has to be in an `async` block or an `async fn`, and in no closure
// or function within that.

async fn tide() -> u32 {
    3
}

fn plain() -> u32 {
    tide().await
}

async fn with_a_closure() -> u32 {
    let asked = |n: u32| n + tide().await;
    asked(1)
}

async fn with_a_function() -> u32 {
    fn inside() -> u32 {
        tide().await
    }
    inside() + tide().await
}

async fn as_a_method() -> u32 {
    tide().await()
}

fn main() {
    let block = async { tide().await };
    let _ = (block, plain(), with_a_closure(), with_a_function(), as_a_method());
}
