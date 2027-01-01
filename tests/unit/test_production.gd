# tests/unit/test_production.gd
extends GutTest

func test_enqueue_and_size():
	var q = Production.new_queue()
	Production.enqueue(q, "riflebot", 5.0)
	assert_eq(Production.queue_size(q), 1)

func test_tick_partial_no_complete():
	var q = Production.new_queue()
	Production.enqueue(q, "riflebot", 5.0)
	var done = Production.tick(q, 2.0)
	assert_eq(done.size(), 0)
	assert_eq(Production.queue_size(q), 1)

func test_tick_complete():
	var q = Production.new_queue()
	Production.enqueue(q, "riflebot", 5.0)
	var done = Production.tick(q, 5.0)
	assert_eq(done.size(), 1)
	assert_eq(done[0], "riflebot")
	assert_eq(Production.queue_size(q), 0)

func test_multi_item_sequential():
	var q = Production.new_queue()
	Production.enqueue(q, "a", 2.0)
	Production.enqueue(q, "b", 2.0)
	var d1 = Production.tick(q, 2.0)
	assert_eq(d1, ["a"])
	var d2 = Production.tick(q, 2.0)
	assert_eq(d2, ["b"])
	assert_eq(Production.queue_size(q), 0)

func test_cancel():
	var q = Production.new_queue()
	Production.enqueue(q, "a", 2.0)
	Production.enqueue(q, "b", 2.0)
	var id = Production.cancel(q, 0)
	assert_eq(id, "a")
	assert_eq(Production.queue_size(q), 1)

func test_progress():
	var q = Production.new_queue()
	Production.enqueue(q, "a", 4.0)
	Production.tick(q, 2.0)
	assert_almost_eq(Production.current_progress(q), 0.5, 0.001)

func test_cancel_refund_queued_full_and_in_progress_proportional():
	var q = Production.new_queue()
	Production.enqueue(q, "a", 10.0, {Economy.Res.OIL: 100, Economy.Res.IRON: 40})
	Production.enqueue(q, "b", 10.0, {Economy.Res.OIL: 100})
	# Head item half-built: refund is 50% of its cost.
	assert_eq(Production.cancel_refund(q, 1), {Economy.Res.OIL: 100})
	Production.tick(q, 5.0)
	var head_refund := Production.cancel_refund(q, 0)
	assert_eq(int(head_refund[Economy.Res.OIL]), 50)
	assert_eq(int(head_refund[Economy.Res.IRON]), 20)
	# Legacy items without a stored cost use the caller's fallback.
	var legacy = Production.new_queue()
	Production.enqueue(legacy, "x", 4.0)
	assert_eq(Production.cancel_refund(legacy, 0, {Economy.Res.OIL: 30}), {Economy.Res.OIL: 30})
	assert_true(Production.cancel_refund(legacy, 5).is_empty())
