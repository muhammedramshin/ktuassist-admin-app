import 'package:flutter/material.dart';
import '../../core/api.dart';
import '../../core/json.dart';

class ContributionEarningsPage extends StatefulWidget {
  const ContributionEarningsPage({super.key, this.materialId});
  final dynamic materialId;
  @override
  State<ContributionEarningsPage> createState() => _ContributionEarningsPageState();
}

class _ContributionEarningsPageState extends State<ContributionEarningsPage> {
  final minimum = TextEditingController(), handwritten = TextEditingController(), typed = TextEditingController(), material = TextEditingController(), amount = TextEditingController(), reason = TextEditingController();
  String handUnit = 'module', typedUnit = 'module';
  List<dynamic> withdrawals = [];
  int page = 1; bool hasNext = false, busy = false, loading = true;
  String? error, notice;
  @override
  void initState() { super.initState(); material.text = widget.materialId?.toString() ?? ''; load(); }
  @override
  void dispose() { for (final c in [minimum, handwritten, typed, material, amount, reason]) { c.dispose(); } super.dispose(); }
  String money(dynamic p) => p == null ? '' : ((num.tryParse('$p') ?? 0) / 100).toStringAsFixed(2);
  int? paise(String value) { final n = double.tryParse(value); return n == null || n <= 0 ? null : (n * 100).round(); }
  Future<void> load() async {
    try {
      final s = asMap(unwrap(await api.get('admin/contribution-program')));
      final rates = asMap(s['rates']); final hand = asMap(rates['handwritten']); final type = asMap(rates['typed']);
      minimum.text = money(s['minimum_paise']); handwritten.text = money(hand['amount_paise']); typed.text = money(type['amount_paise']);
      handUnit = hand['unit']?.toString() ?? 'module'; typedUnit = type['unit']?.toString() ?? 'module';
      await loadWithdrawals(1);
      if (mounted) setState(() { loading = false; error = null; });
    } catch(e) { if (mounted) setState(() { loading = false; error = errorText(e); }); }
  }
  Future<void> loadWithdrawals(int n) async {
    final result = asMap(unwrap(await api.get('admin/contribution-withdrawals', query: {'page': n})));
    if (mounted) setState(() { withdrawals = result['data'] is List ? result['data'] as List : []; page = n; hasNext = result['next_page_url'] != null; });
  }
  Future<void> run(Future<void> Function() task, String message) async {
    if (busy) return; setState(() { busy = true; error = null; notice = null; });
    try { await task(); if (mounted) setState(() => notice = message); }
    catch(e) { if (mounted) setState(() => error = errorText(e)); }
    finally { if (mounted) setState(() => busy = false); }
  }
  Widget input(String title, TextEditingController c, {bool number = false}) => Padding(padding: const EdgeInsets.only(bottom: 12), child: TextField(controller: c, keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text, decoration: InputDecoration(labelText: title, border: const OutlineInputBorder())));
  Widget unit(String label, String value, ValueChanged<String?> change) => DropdownButtonFormField<String>(initialValue: value, decoration: InputDecoration(labelText: label), items: const ['page','module','subject'].map((v) => DropdownMenuItem(value:v,child:Text('Per $v'))).toList(), onChanged: change);
  Future<void> review(Map<String,dynamic> w, String status) async {
    final c = TextEditingController();
    final value = await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:Text(status == 'paid' ? 'Confirm payment sent' : 'Reject withdrawal'),content:TextField(controller:c,decoration:InputDecoration(labelText:status == 'paid' ? 'Payment reference' : 'Reason for student')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Confirm'))]));
    c.dispose(); if (value == null || value.isEmpty) return;
    await run(() async { await api.post('admin/contribution-withdrawals/${w['id']}/review', {'status':status, if(status=='paid') 'payment_reference':value, if(status=='rejected') 'rejection_reason':value}); await loadWithdrawals(page); }, 'Withdrawal reviewed.');
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar:AppBar(title:const Text('Contribution earnings')),body:loading ? const Center(child:CircularProgressIndicator()) : ListView(padding:const EdgeInsets.all(20),children:[
    if(error!=null) Text(error!,style:const TextStyle(color:Colors.red)), if(notice!=null) Text(notice!,style:const TextStyle(color:Colors.green)),
    const Text('Program settings',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)), const SizedBox(height:12),
    input('Minimum withdrawal (₹)',minimum,number:true), input('Handwritten rate (₹; blank if unset)',handwritten,number:true), unit('Handwritten unit',handUnit,(v)=>setState(()=>handUnit=v!)), const SizedBox(height:12), input('Typed rate (₹; blank if unset)',typed,number:true), unit('Typed unit',typedUnit,(v)=>setState(()=>typedUnit=v!)), const SizedBox(height:12),
    FilledButton(onPressed:busy ? null : () { final min=paise(minimum.text); if(min==null || (handwritten.text.isNotEmpty && paise(handwritten.text)==null) || (typed.text.isNotEmpty && paise(typed.text)==null)) { setState(()=>error='Enter valid positive amounts.'); return; } run(() async {await api.put('admin/contribution-program',{'minimum_paise':min,'rates':{'handwritten':handwritten.text.isEmpty ? null : {'amount_paise':paise(handwritten.text),'unit':handUnit},'typed':typed.text.isEmpty ? null : {'amount_paise':paise(typed.text),'unit':typedUnit}}});},'Settings saved.'); },child:const Text('Save settings')),
    const SizedBox(height:28), const Text('Award an approved material',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)), const SizedBox(height:12), input('Material ID',material,number:true), input('Reward (₹)',amount,number:true), FilledButton(onPressed:busy ? null : () { final id=int.tryParse(material.text), p=paise(amount.text); if(id==null || p==null) {setState(()=>error='Enter a valid material ID and amount.');return;} run(() async {await api.post('admin/materials/$id/cash-award',{'amount_paise':p});},'Cash reward credited.'); },child:const Text('Award cash')),
    const SizedBox(height:12), input('Correction reason',reason), OutlinedButton(onPressed:busy ? null : () { final id=int.tryParse(material.text), p=paise(amount.text); if(id==null || p==null || reason.text.trim().isEmpty) { setState(()=>error='Enter material ID, amount and correction reason.'); return; } run(() async { await api.post('admin/materials/$id/cash-correction',{'amount_paise':p,'reason':reason.text.trim()}); },'Correction recorded.'); },child:const Text('Deduct reward amount')),
    const SizedBox(height:28), const Text('Withdrawal requests',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)), if(withdrawals.isEmpty) const Padding(padding:EdgeInsets.all(12),child:Text('No requests on this page.')),
    ...withdrawals.map((entry) { final w=asMap(entry); final d=asMap(w['payout_details']); return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${w['user_name']} · ₹${money(w['amount_paise'])} · ${w['status']}',style:const TextStyle(fontWeight:FontWeight.bold)),Text('${w['user_email']}'),Text(w['method']=='upi' ? 'UPI: ${d['upi_id']}' : 'Bank: ${d['account_name']} · ${d['account_number']} · ${d['ifsc']}'),if(w['payment_reference']!=null) Text('Reference: ${w['payment_reference']}'),if(w['rejection_reason']!=null) Text('Reason: ${w['rejection_reason']}'),if(w['status']=='pending') Wrap(spacing:10,children:[FilledButton(onPressed:busy?null:()=>review(w,'paid'),child:const Text('Mark paid')),OutlinedButton(onPressed:busy?null:()=>review(w,'rejected'),child:const Text('Reject'))])]))); }),
    Row(children:[TextButton(onPressed:page<=1?null:()=>run(()=>loadWithdrawals(page-1),'Page loaded.'),child:const Text('Previous')),Text('Page $page'),TextButton(onPressed:!hasNext?null:()=>run(()=>loadWithdrawals(page+1),'Page loaded.'),child:const Text('Next'))])
  ]));
}
